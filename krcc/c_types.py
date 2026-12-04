"""Type rules and machine representations for the supported C subset."""

SCALAR_TYPES = ("int", "char")


def is_pointer_type(type_name):
    if not isinstance(type_name, str) or not type_name.endswith(" *"):
        return False
    pointee = type_name[:-2]
    return pointee in SCALAR_TYPES or is_pointer_type(pointee)


def pointee_type(pointer_type):
    if is_pointer_type(pointer_type):
        return pointer_type[:-2]
    return None


def is_supported_type(type_name):
    return type_name in SCALAR_TYPES or is_pointer_type(type_name)


def pointer_to(base_type):
    if not is_supported_type(base_type):
        raise ValueError(f"unsupported pointer base type: {base_type}")
    return f"{base_type} *"


def can_assign(target_type, source_type, null_pointer_constant=False):
    if target_type == source_type:
        return True
    if target_type in SCALAR_TYPES and source_type in SCALAR_TYPES:
        return True
    return (
        is_pointer_type(target_type)
        and source_type == "int"
        and null_pointer_constant
    )


def size_of(type_name):
    if type_name == "char":
        return 1
    if type_name == "int" or is_pointer_type(type_name):
        return 4
    return None


def alignment_of(type_name):
    size = size_of(type_name)
    if size is None:
        return None
    return min(size, 4)


def load_instruction(type_name):
    # Plain char is signed in this compiler.
    if type_name == "char":
        return "LDBS"
    if type_name == "int" or is_pointer_type(type_name):
        return "LDW"
    raise ValueError(f"unsupported load type: {type_name}")


def store_instruction(type_name):
    if type_name == "char":
        return "STB"
    if type_name == "int" or is_pointer_type(type_name):
        return "STW"
    raise ValueError(f"unsupported store type: {type_name}")
