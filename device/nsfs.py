"""Host-side NSFS key/value storage for BMI requests."""

from __future__ import annotations

import base64
import copy
import json
import struct
from pathlib import Path
from time import time


NS_CREATE = 0x01    #Create a new namespace
NS_DELETE = 0x02    #Delete an existing namespace
FILE_CREATE = 0x10  #Create a new file in a namespace
FILE_DELETE = 0x11  #Delete an existing file in a namespace
FILE_APPEND = 0x12  #Append bytes to an existing file in a namespace
FILE_REWRITE = 0x13 #Replace all bytes in a file in a namespace
DIR_CREATE = 0x20   #Create a new directory in a namespace  
DIR_DELETE = 0x21   #Delete an existing directory in a namespace
NSFS_INDEX = 0x30   #Return active namespace file/dir index
BMI_READ_FILE = 0x31 #Read a byte range from a file manifest
NSFS_INDEX_ALL = 0x32

NSFS_CHUNK_SIZE = 1024
NSFS_OK = 0
NSFS_EINVAL = 22
NSFS_ENOENT = 2
NSFS_EEXIST = 17
NSFS_ENOTEMPTY = 39
NSFS_E2BIG = 7
NSFS_TYPE_FILE = 1
NSFS_TYPE_DIR = 2
NSFS_INDEX_MAX_PAYLOAD = 4096 - 12
NSFS_MAX_NAMESPACES = 4


class NSFSStore:        # class NSFSStore: deal with KV store for NSFS
    """Tiny JSON-backed KV store used by the VM for NSFS debugging."""

    def __init__(self, path="nsfs_store.json", verbose=False):
        self.path = Path(path)
        self.verbose = verbose
        self.data = self._load()

    def debug(self, message):
        if self.verbose:
            print(message)
    # load the data from the JSON file, if it does not exist, return a default structure
    # 
    def _load(self):
        if not self.path.exists():
            return {"version": 1, "next_txid": 1, "next_chunk_id": 1, "kv": {}}

        with self.path.open("r", encoding="utf-8") as f:
            data = json.load(f)

        data.setdefault("version", 1)
        data.setdefault("next_txid", 1)
        data.setdefault("next_chunk_id", 1)
        data.setdefault("kv", {})
        return data
    # flush the data to the JSON file, using a temporary file and atomic replace
    # 
    def _flush(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.path.with_suffix(self.path.suffix + ".tmp")
        with tmp.open("w", encoding="utf-8") as f:
            json.dump(self.data, f, indent=2, sort_keys=True)
            f.write("\n")
        tmp.replace(self.path)
    # generate a key for the KV store based on namespace and parts
    #
    def _key(self, namespace, *parts):
        return ":".join(("ns", str(namespace), *map(str, parts)))
    # generate a transaction ID and increment the next_txid counter
    #
    def _txid(self):
        txid = self.data["next_txid"]
        self.data["next_txid"] = txid + 1
        return txid
    # generate a chunk ID and increment the next_chunk_id counter
    #
    def _chunk_id(self):
        chunk_id = self.data["next_chunk_id"]
        self.data["next_chunk_id"] = chunk_id + 1
        return chunk_id
    # append a log entry to the KV store for a given namespace and operation, with optional fields
    #
    def _append_log(self, namespace, op, **fields):
        txid = self._txid()
        self.data["kv"][self._key(namespace, "log", txid)] = {
            "op": op,
            "time": time(),
            **fields,
        }
        return txid
    # check if a namespace exists in the KV store by looking for its meta key
    #
    def namespace_exists(self, namespace):
        return self._key(namespace, "meta") in self.data["kv"]
    # decode a path from a payload, ensuring it is a valid UTF-8 string and starts with a slash
    #
    def _decode_path(self, payload):
        path = payload.decode("utf-8").strip("\x00")
        if not path:
            return None
        if not path.startswith("/"):
            path = "/" + path
        while len(path) > 1 and path.endswith("/"):
            path = path[:-1]
        return path
    # generate a key for a path in a given namespace
    #
    def _path_key(self, namespace, path):
        return self._key(namespace, "path", path)
    # generate a key for a chunk in a given namespace
    #
    def _chunk_key(self, namespace, chunk_id):
        return self._key(namespace, "chunk", chunk_id)
    # generate a key for a file version in a given namespace and path
    #
    def _filever_key(self, namespace, path, version):
        return self._key(namespace, "filever", path, version)
    # determine the entry type for an index entry based on the node's type
    #
    def _index_entry_type(self, node):
        if node.get("type") == "file":
            return NSFS_TYPE_FILE
        if node.get("type") == "dir":
            return NSFS_TYPE_DIR
        return 0
    # decode a file payload that may contain a path and optional data, returning the path and remaining data
    #
    def _decode_file_payload(self, payload):
        """Decode path-only or u32 path_len + path + data payloads."""
        if len(payload) >= 4:
            path_len = int.from_bytes(payload[:4], "little")
            if 0 < path_len <= len(payload) - 4:
                raw_path = payload[4:4 + path_len]
                path = self._decode_path(raw_path)
                if path is not None:
                    return path, payload[4 + path_len:]

        path = self._decode_path(payload)
        if path is None:
            return None, b""
        return path, b""
    # read a chunk of data from the KV store for a given namespace and chunk ID, 
    # returning the decoded bytes or None if not found
    #
    def _read_chunk(self, namespace, chunk_id):
        node = self.data["kv"].get(self._chunk_key(namespace, chunk_id))
        if node is None:
            return None
        return base64.b64decode(node["data"].encode("ascii"))
    # write a chunk of data to the KV store for a given namespace, returning the new chunk ID
    #
    def _put_chunk(self, namespace, data):
        chunk_id = self._chunk_id()
        self.data["kv"][self._chunk_key(namespace, chunk_id)] = {
            "size": len(data),
            "data": base64.b64encode(data).decode("ascii"),
        }
        return chunk_id
    # write multiple chunks of data to the KV store for a given namespace, returning a list of new chunk IDs
    #   
    def _put_chunks(self, namespace, data):
        chunk_ids = []
        for offset in range(0, len(data), NSFS_CHUNK_SIZE):
            chunk_ids.append(self._put_chunk(namespace, data[offset:offset + NSFS_CHUNK_SIZE]))
        return chunk_ids
    # read the last chunk of a file in a given namespace, returning the chunk ID and data, or None if not found
    #
    def _tail_chunk(self, namespace, chunks):
        if not chunks:
            return None, b""
        chunk_id = chunks[-1]
        data = self._read_chunk(namespace, chunk_id)
        if data is None:
            return None, None
        if len(data) >= NSFS_CHUNK_SIZE:
            return None, b""
        return chunk_id, data
    # save the old version of a file manifest in the KV store for a given namespace and path, returning the new key
    #
    def _save_old_version(self, namespace, path, manifest):
        key = self._filever_key(namespace, path, manifest["version"])
        self.data["kv"][key] = copy.deepcopy(manifest)
        return key
    
    # make a new namespace, if it already exists, return NSFS_EEXIST
    #
    def create_namespace(self, namespace): 
        key = self._key(namespace, "meta")
        if key in self.data["kv"]:
            return NSFS_EEXIST, b""

        txid = self._append_log(namespace, "ns_create")
        self.data["kv"][key] = {
            "env": {},
            "admissions": [],
            "version": 1,
            "checkpoint": None,
            "created_txid": txid,
        }
        self.data["kv"][self._key(namespace, "checkpoint")] = {
            "root": {"type": "dir", "children": {}}
        }
        self._flush()
        return NSFS_OK, b""
    
    # delete a namespace, if it does not exist, return NSFS_ENOENT
    #
    def delete_namespace(self, namespace):
        prefix = self._key(namespace)
        keys = [key for key in self.data["kv"] if key == prefix or key.startswith(prefix + ":")]
        if not keys:
            return NSFS_ENOENT, b""

        for key in keys:
            del self.data["kv"][key]
        self._flush()
        return NSFS_OK, b""
    
    # create a new file in a namespace, if it already exists, return NSFS_EEXIST
    def create_file(self, namespace, payload):
        if not self.namespace_exists(namespace):
            return NSFS_ENOENT, b""
        path, initial_data = self._decode_file_payload(payload)
        if path is None:
            return NSFS_EINVAL, b""
        # get the key for the file path in the namespace, check if it already exists and is not deleted,
        # if so, return NSFS_EEXIST, otherwise create new chunks for the initial data,
        #  append a log entry for the file creation, and write a new manifest to the KV store
        key = self._path_key(namespace, path)
        node = self.data["kv"].get(key)
        if node is not None and not node.get("deleted", False):
            return NSFS_EEXIST, b""

        chunk_ids = self._put_chunks(namespace, initial_data)
        txid = self._append_log(namespace, "file_create", path=path)
        self.data["kv"][key] = {
            "type": "file",
            "version": 1,
            "size": len(initial_data),
            "chunks": chunk_ids,
            "tail": chunk_ids[-1] if chunk_ids and len(initial_data) % NSFS_CHUNK_SIZE else None,
            "previous": None,
            "deleted": False,
            "created_txid": txid,
            "modified_txid": txid,
        }
        self._flush()
        self.debug(f"[NSFS] create file ns={namespace} path={path} size={len(initial_data)} chunks={len(chunk_ids)} version=1")
        return NSFS_OK, b""
    # append bytes to an existing file in a namespace, if it does not exist, return NSFS_ENOENT
    #
    def append_file(self, namespace, payload):
        if not self.namespace_exists(namespace):
            return NSFS_ENOENT, b""
        # decode the payload to get the path and data to append
        path, append_data = self._decode_file_payload(payload)
        if path is None:
            return NSFS_EINVAL, b""
        # get the manifest for the file, if it does not exist or is not a file, return NSFS_ENOENT
        key = self._path_key(namespace, path)
        manifest = self.data["kv"].get(key)
        if manifest is None or manifest.get("type") != "file" or manifest.get("deleted", False):
            return NSFS_ENOENT, b""
        # save the old version of the manifest, create a new manifest with updated size and chunks, 
        # and write it back to the KV store
        old_version_key = self._save_old_version(namespace, path, manifest)
        # create a deep copy of the manifest to modify
        new_manifest = copy.deepcopy(manifest)
        # get the current chunks and remaining data to append, find the tail chunk if it exists,
        # and if there is a tail chunk and remaining data, merge them if possible
        chunks = list(new_manifest.get("chunks", []))
        remaining = append_data
        tail_id, tail_data = self._tail_chunk(namespace, chunks)
        if tail_data is None:
            return NSFS_EINVAL, b""
        # if there is a tail chunk we merge it with the remaining data, otherwise create new chunks
        reused_tail = False
        if tail_id is not None and remaining:
            space = NSFS_CHUNK_SIZE - len(tail_data)
            merged = tail_data + remaining[:space]
            chunks[-1] = self._put_chunk(namespace, merged)
            remaining = remaining[space:]
            # if we merged the tail chunk, we set reused_tail to True to mark tail was replaced
            reused_tail = True

        # if there is no tail chunk and remaining data, create new chunks for it
        chunks.extend(self._put_chunks(namespace, remaining))
        # append a log entry for the file append operation, 
        # update the manifest with new size, version, chunks, 
        # and tail, and write it back to the KV store
        txid = self._append_log(
            namespace,
            "file_append",
            path=path,
            bytes=len(append_data),
            old_version=manifest["version"],
            new_version=manifest["version"] + 1,
        )
        # update the our new manifest with new size, version, chunks, tail, previous version key, and modified txid
        new_size = manifest["size"] + len(append_data)
        new_manifest.update({
            "version": manifest["version"] + 1,
            "size": new_size,
            "chunks": chunks,
            "tail": chunks[-1] if chunks and new_size % NSFS_CHUNK_SIZE else None,
            "previous": old_version_key,
            "modified_txid": txid,
        })
        # update the manifest with new one back to the KV store and flush the changes
        self.data["kv"][key] = new_manifest
        # flush the changes to the JSON file
        self._flush()
        self.debug(
            f"[NSFS] append file ns={namespace} path={path} bytes={len(append_data)} "
            f"size={new_size} chunks={len(chunks)} version={new_manifest['version']} tail_replaced={reused_tail}"
        )
        return NSFS_OK, b""

    def rewrite_file(self, namespace, payload):
        if not self.namespace_exists(namespace):
            return NSFS_ENOENT, b""
        path, replacement_data = self._decode_file_payload(payload)
        if path is None:
            return NSFS_EINVAL, b""

        key = self._path_key(namespace, path)
        manifest = self.data["kv"].get(key)
        if manifest is not None and manifest.get("type") != "file":
            return NSFS_EEXIST, b""

        old_version_key = None
        if manifest is not None:
            old_version_key = self._save_old_version(namespace, path, manifest)
            version = manifest["version"] + 1
        else:
            version = 1

        chunks = self._put_chunks(namespace, replacement_data)
        txid = self._append_log(
            namespace,
            "file_rewrite",
            path=path,
            bytes=len(replacement_data),
            old_version=manifest["version"] if manifest is not None else None,
            new_version=version,
        )
        new_manifest = {
            "type": "file",
            "version": version,
            "size": len(replacement_data),
            "chunks": chunks,
            "tail": chunks[-1] if chunks and len(replacement_data) % NSFS_CHUNK_SIZE else None,
            "previous": old_version_key,
            "deleted": False,
            "created_txid": manifest.get("created_txid", txid) if manifest is not None else txid,
            "modified_txid": txid,
        }
        self.data["kv"][key] = new_manifest
        self._flush()
        self.debug(
            f"[NSFS] rewrite file ns={namespace} path={path} bytes={len(replacement_data)} "
            f"chunks={len(chunks)} version={version}"
        )
        return NSFS_OK, b""

    # delete a file in a namespace, if it does not exist, return NSFS_ENOENT
    # 
    def delete_file(self, namespace, payload):
        if not self.namespace_exists(namespace):
            return NSFS_ENOENT, b""
        path = self._decode_path(payload)
        if path is None:
            return NSFS_EINVAL, b""
        # get the manifest for the file, if it does not exist or is not a file, return NSFS_ENOENT
        key = self._path_key(namespace, path)
        node = self.data["kv"].get(key)
        if node is None or node.get("type") != "file" or node.get("deleted", False):
            return NSFS_ENOENT, b""
        # save the old version of the manifest, append a log entry for the file delete operation,
        # create a tombstone manifest with incremented version, deleted flag, previous version key,
        # and modified txid, and write it back to the KV store
        old_version_key = self._save_old_version(namespace, path, node)
        txid = self._append_log(namespace, "file_delete", path=path, old_version=node["version"])
        tombstone = copy.deepcopy(node)
        tombstone.update({
            "version": node["version"] + 1,
            "deleted": True,
            "previous": old_version_key,
            "modified_txid": txid,
        })
        self.data["kv"][key] = tombstone
        self._flush()
        self.debug(f"[NSFS] delete file ns={namespace} path={path} tombstone_version={tombstone['version']}")
        return NSFS_OK, b""

    # create a new directory in a namespace, if it already exists, return NSFS_EEXIST
    #
    def create_dir(self, namespace, payload):
        if not self.namespace_exists(namespace):
            return NSFS_ENOENT, b""
        # decode the payload to get the path of the directory to create
        path = self._decode_path(payload)
        if path is None:
            return NSFS_EINVAL, b""

        key = self._path_key(namespace, path)
        if key in self.data["kv"]:
            return NSFS_EEXIST, b""
        # append a log entry for the directory creation operation, create a new directory node with type "dir",
        # empty children, created and modified txid, and write it back to the KV store
        txid = self._append_log(namespace, "dir_create", path=path)
        self.data["kv"][key] = {
            "type": "dir",
            "children": {},
            "created_txid": txid,
            "modified_txid": txid,
        }
        self._flush()
        return NSFS_OK, b""

    def delete_dir(self, namespace, payload):
        path = self._decode_path(payload)
        print("path=",path,"ns=",namespace)
        if path is None:
            return NSFS_EINVAL, b""

        key = self._path_key(namespace, path)
        node = self.data["kv"].get(key)
        if node is None or node.get("type") != "dir":
            return NSFS_ENOENT, b""
        
        # check if the directory is empty by looking for any keys that start with the directory's path
        child_prefix = key.rstrip("/") + "/"
        print("child",child_prefix)
  
        # Find all descendant paths (files and subdirectories) under this directory
        # that are not already deleted
        prefix_len = len(child_prefix)
        descendants = []
        for other_key, other_node in self.data["kv"].items():
            if other_key.startswith(child_prefix):
                # Skip already-deleted nodes
                if other_node.get("deleted", False):
                    continue
                descendants.append((other_key, other_node))
        
        # Sort descendants by key length descending so we delete deepest paths first
        # (not strictly necessary here, but good for consistency)
        descendants.sort(key=lambda x: len(x[0]), reverse=True)
        
        # Mark each descendant as deleted with a tombstone
        for desc_key, desc_node in descendants:
            desc_path = desc_key[prefix_len:]  # relative path from the dir being deleted
            # Build full path for logging
            full_path = path.rstrip("/") + "/" + desc_path
            
            # Save old version if it's a file
            old_version_key = None
            if desc_node.get("type") == "file":
                old_version_key = self._save_old_version(namespace, full_path, desc_node)
            
            # Append log entry
            txid = self._append_log(
                namespace,
                "dir_delete_child",
                path=full_path,
                parent_dir=path,
                node_type=desc_node.get("type", "unknown"),
            )
            
            # Create tombstone
            tombstone = copy.deepcopy(desc_node)
            tombstone.update({
                "version": desc_node.get("version", 1) + 1,
                "deleted": True,
                "previous": old_version_key,
                "modified_txid": txid,
            })
            self.data["kv"][desc_key] = tombstone
        
        # Append a log entry for the directory deletion operation
        self._append_log(namespace, "dir_delete", path=path, children_deleted=len(descendants))
        
        # Mark the directory itself as deleted (tombstone) rather than removing it entirely
        txid = self._append_log(namespace, "dir_delete", path=path)
        dir_tombstone = copy.deepcopy(node)
        dir_tombstone.update({
            "deleted": True,
            "modified_txid": txid,
        })
        self.data["kv"][key] = dir_tombstone
        
  
  
        self._flush()
        print(f"[NSFS] delete dir ns={namespace} path={path} descendants_marked_deleted={len(descendants)}")
        return NSFS_OK, b""

    def _namespace_index_entries(self, namespace):
        prefix = self._key(namespace, "path") + ":"
        entries = []
        # iterate over all keys in the KV store that start with the namespace's path prefix,
        # skipping deleted nodes and nodes with unknown types, and packing the entry type, size, 
        # version, and path into a binary payload        
        #
        for key, node in sorted(self.data["kv"].items()):
            if not key.startswith(prefix):
                continue
            if node.get("deleted", False):
                continue
            # determine the entry type for the node, if it is 0 (unknown), skip it
            entry_type = self._index_entry_type(node)
            if entry_type == 0:
                continue
            path = key[len(prefix):]
            path_bytes = path.encode("utf-8")
            entries.append((
                entry_type,
                int(node.get("size", 0)),
                int(node.get("version", 1)),
                path_bytes,
            ))
        return entries

    def namespace_index(self, namespace):
        if not self.namespace_exists(namespace):
            return NSFS_ENOENT, b""

        entries = []
        for entry_type, size, version, path_bytes in self._namespace_index_entries(namespace):
            entries.append(struct.pack(
                "<LLLL",
                entry_type,
                size,
                version,
                len(path_bytes),
            ) + path_bytes + b"\x00" * ((4 - (len(path_bytes) % 4)) % 4))

        # pack the number of entries and concatenate all entries into a single payload,
        # if the payload exceeds the maximum allowed size, return NSFS_E2BIG
        payload = struct.pack("<L", len(entries)) + b"".join(entries)
        if len(payload) > NSFS_INDEX_MAX_PAYLOAD:
            return NSFS_E2BIG, b""

        self.debug(f"[NSFS] index ns={namespace} entries={len(entries)} bytes={len(payload)}")
        return NSFS_OK, payload

    def namespace_index_all(self):
        namespace_ids = sorted({
            int(key[3:-5])
            for key in self.data["kv"]
            if key.startswith("ns:") and key.endswith(":meta") and key[3:-5].isdigit()
        })
        if len(namespace_ids) > NSFS_MAX_NAMESPACES:
            return NSFS_E2BIG, b""

        payload = bytearray(struct.pack("<L", len(namespace_ids)))
        payload.extend(b"".join(struct.pack("<L", namespace) for namespace in namespace_ids))
        all_entries = []
        for namespace in namespace_ids:
            for entry_type, size, version, path_bytes in self._namespace_index_entries(namespace):
                all_entries.append(struct.pack(
                    "<LLLLL",
                    namespace,
                    entry_type,
                    size,
                    version,
                    len(path_bytes),
                ) + path_bytes + b"\x00" * ((4 - (len(path_bytes) % 4)) % 4))

        payload.extend(struct.pack("<L", len(all_entries)))
        payload.extend(b"".join(all_entries))
        if len(payload) > NSFS_INDEX_MAX_PAYLOAD:
            return NSFS_E2BIG, b""

        self.debug(
            f"[NSFS] index all namespaces={len(namespace_ids)} "
            f"entries={len(all_entries)} bytes={len(payload)}"
        )
        return NSFS_OK, bytes(payload)
    # read a byte range from a file manifest in a namespace, returning the requested bytes or an error code
    #
    def read_file(self, namespace, payload):
        if not self.namespace_exists(namespace):
            return NSFS_ENOENT, b""
        if len(payload) < 12:
            return NSFS_EINVAL, b""
        # unpack the payload to get the path length, offset, and length of the requested byte range
        path_len, offset, length = struct.unpack("<LLL", payload[:12])
        if path_len == 0 or path_len > len(payload) - 12:
            return NSFS_EINVAL, b""
        # decode the path from the payload, if it is invalid, return NSFS_EINVAL
        path = self._decode_path(payload[12:12 + path_len])
        if path is None:
            return NSFS_EINVAL, b""
        # get the manifest for the file, if it does not exist, is not a file, or is deleted, return NSFS_ENOENT
        manifest = self.data["kv"].get(self._path_key(namespace, path))
        if manifest is None or manifest.get("type") != "file" or manifest.get("deleted", False):
            return NSFS_ENOENT, b""
        # check if the requested offset and length are valid, if not, return NSFS_OK with an empty payload
        size = int(manifest.get("size", 0))
        if offset >= size or length == 0:
            return NSFS_OK, b""
        # calculate the end of the requested byte range, initialize a result bytearray, 
        # and iterate over the chunks in the manifest
        #
        end = min(size, offset + length)
        result = bytearray()
        cursor = 0
        for chunk_id in manifest.get("chunks", []):
            chunk = self._read_chunk(namespace, chunk_id)
            if chunk is None:
                return NSFS_EINVAL, b""
            chunk_end = cursor + len(chunk)
            if chunk_end > offset and cursor < end:
                start_in_chunk = max(offset - cursor, 0)
                end_in_chunk = min(end - cursor, len(chunk))
                result.extend(chunk[start_in_chunk:end_in_chunk])
            cursor = chunk_end
            if cursor >= end:
                break

        self.debug(f"[NSFS] read file ns={namespace} path={path} offset={offset} bytes={len(result)}")
        return NSFS_OK, bytes(result)

    # handle_packet: dispatches the packet to the appropriate handler based on opcode
    # func will add new fetures to NSFS 
    def handle_packet(self, packet):
        opcode = packet["opcode"]
        namespace = packet["namespace"]

        if opcode == NS_CREATE:
            return self.create_namespace(namespace)
        if opcode == NS_DELETE:
            return self.delete_namespace(namespace)
        if opcode == FILE_CREATE:
            return self.create_file(namespace, packet["payload"])
        if opcode == FILE_DELETE:
            return self.delete_file(namespace, packet["payload"])
        if opcode == FILE_APPEND:
            return self.append_file(namespace, packet["payload"])
        if opcode == FILE_REWRITE:
            return self.rewrite_file(namespace, packet["payload"])
        if opcode == DIR_CREATE:
            return self.create_dir(namespace, packet["payload"])
        if opcode == DIR_DELETE:
            return self.delete_dir(namespace, packet["payload"])
        if opcode == NSFS_INDEX:
            return self.namespace_index(namespace)
        if opcode == NSFS_INDEX_ALL:
            return self.namespace_index_all()
        if opcode == BMI_READ_FILE:
            return self.read_file(namespace, packet["payload"])

        return NSFS_EINVAL, b""
