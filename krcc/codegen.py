from sys import prefix
from registers import RegisterAllocator, RegisterAllocationError

from nodes import (
    TranslationUnit,
    Function,
    Print,
    Return,
    IntLiteral,
    CharLiteral,
    BoolLiteral,
    StringLiteral,
    VariableDeclaration,
    Variable,
    AddressOf,
    Dereference,
    ArraySubscript,
    Assignment,
    PointerAssignment,
    ArrayAssignment,
    BinaryExpression,
    UnaryExpression,
    IfStatement,
    While,
    DoWhile,
    CallExpression,
    CallStatement,
)
from c_types import (
    is_supported_type,
    load_instruction,
    size_of,
    store_instruction,
)


# ================================================================
# KR32 ABI v1.0 — REGISTER AND CALLING CONVENTION
# ================================================================
#
# REGISTER ROLES:
#
#   R0        = Hardwired ZERO register
#
#   R1-R4     = Argument registers (arg0..arg3)
#               Also used for return values (R1-R4)
#               Caller-saved / volatile
#
#   R5-R11    = General-purpose working registers
#               Callee-saved / preserved
#
#   R12       = General-purpose working register
#               Callee-saved / preserved
#
#   R13       = SP (Stack Pointer)
#   R14       = FP (Frame Pointer)
#   R15       = LR (Link Register)
#
# CALLING CONVENTION:
#
#   1. Arguments 0-3 are passed in R1-R4.
#   2. Additional arguments are passed on the stack.
#   3. Return values are returned in R1-R4.
#   4. R1-R4 may be modified by the callee.
#   5. R5-R12 must be preserved by the callee.
#      Save only registers actually modified.
#   6. SP must be restored before returning.
#   7. FP must be preserved by the callee.
#   8. LR must be preserved across nested function calls.
#      A leaf function need not save LR if it does not overwrite it.
#   9. Stack grows downward (towards lower addresses).
#  10. PUSH: SP = SP - 4, then MEM[SP] = value.
#  11. POP:  value = MEM[SP], then SP = SP + 4.
#
# VOLATILE REGISTERS:
#   R1-R4
#
# NON-VOLATILE REGISTERS:
#   R5-R12, R14
#
# SPECIAL:
#   R0 = ZERO, R13 = SP, R15 = LR
#
# ================================================================

# Raised when the AST contains something that our
# current KRCC code generator cannot translate.
class CodegenError(Exception):
    pass


class CodeGenerator:
    def __init__(self):
        # Assembly instructions are accumulated here.
        self.output = []
        self.string_data = []
        #label generator counter for unique labels
        self.label_counter = 0
        #set up the register allocator for temporary registers
        self.registers = RegisterAllocator()
        self.active_loop_counters = set()

    def emit(self, instruction, comment=None):
        if comment:
            instruction = f"{instruction:<36} ; {comment}"
        self.output.append(instruction)

    def expression_hint(self, expression, quote_variables=True):
        """Return a compact source-like description for an emitted operand."""
        if isinstance(expression, Variable):
            if quote_variables:
                symbol = getattr(expression, "symbol", None)
                prefix = "" if symbol is None else "*" * symbol.var_type.count(" *")
                name = f"{prefix}{expression.name}"
                if symbol is not None and symbol.array_length is not None:
                    name = f"&{expression.name}"
                return f"'{name}'"
            return expression.name
        if isinstance(expression, IntLiteral):
            return str(expression.value)
        if isinstance(expression, CharLiteral):
            return repr(chr(expression.value))
        if isinstance(expression, BoolLiteral):
            return "true" if expression.value else "false"
        if isinstance(expression, StringLiteral):
            return repr(expression.value)
        if isinstance(expression, AddressOf):
            return f"&{self.expression_hint(expression.operand, quote_variables)}"
        if isinstance(expression, Dereference):
            return f"*{self.expression_hint(expression.operand, quote_variables)}"
        if isinstance(expression, ArraySubscript):
            base = expression.base
            if isinstance(base, Variable):
                symbol = getattr(base, "symbol", None)
                if symbol is not None:
                    stars = "*" * symbol.var_type.count(" *")
                    index = self.expression_hint(expression.index, quote_variables=False)
                    return f"{stars}{base.name}[{index}]"
            return (
                f"{self.expression_hint(expression.base, quote_variables)}"
                f"[{self.expression_hint(expression.index, quote_variables)}]"
            )
        if isinstance(expression, UnaryExpression):
            return (
                f"{expression.operator}"
                f"{self.expression_hint(expression.operand, quote_variables)}"
            )
        if isinstance(expression, BinaryExpression):
            return (
                f"({self.expression_hint(expression.left, quote_variables)} "
                f"{expression.operator} "
                f"{self.expression_hint(expression.right, quote_variables)})"
            )
        if isinstance(expression, CallExpression):
            args = ", ".join(
                self.expression_hint(arg, quote_variables)
                for arg in expression.arguments
            )
            return f"{expression.name}({args})"
        return "value"

    def short_hint(self, expression, limit=32, quote_variables=True):
        hint = self.expression_hint(expression, quote_variables)
        if len(hint) <= limit:
            return hint
        if isinstance(expression, ArraySubscript):
            # Keep the array name and index readable; summarize a complex index.
            base = expression.base
            if isinstance(base, Variable):
                symbol = getattr(base, "symbol", None)
                stars = "" if symbol is None else "*" * symbol.var_type.count(" *")
                return f"{stars}{base.name}[index]"
        return hint[: limit - 3] + "..."

    def expression_variables(self, expression):
        if isinstance(expression, Variable):
            return {expression.name}
        if isinstance(expression, (AddressOf, Dereference, UnaryExpression)):
            return self.expression_variables(expression.operand)
        if isinstance(expression, ArraySubscript):
            return (
                self.expression_variables(expression.base)
                | self.expression_variables(expression.index)
            )
        if isinstance(expression, BinaryExpression):
            return (
                self.expression_variables(expression.left)
                | self.expression_variables(expression.right)
            )
        if isinstance(expression, CallExpression):
            names = set()
            for argument in expression.arguments:
                names |= self.expression_variables(argument)
            return names
        return set()

    def updated_loop_counters(self, statements, candidates):
        counters = set()
        for statement in statements:
            if isinstance(statement, Assignment) and statement.name in candidates:
                value = statement.value
                if (
                    isinstance(value, BinaryExpression)
                    and value.operator in ("+", "-")
                    and (
                        isinstance(value.left, Variable)
                        and value.left.name == statement.name
                        or isinstance(value.right, Variable)
                        and value.right.name == statement.name
                    )
                ):
                    counters.add(statement.name)
            elif isinstance(statement, IfStatement):
                counters |= self.updated_loop_counters(
                    statement.then_body,
                    candidates,
                )
                if statement.else_body:
                    counters |= self.updated_loop_counters(
                        statement.else_body,
                        candidates,
                    )
        return counters

    # get a new unique label with the given prefix
    def new_label(self, prefix):
        label = f"{prefix}_{self.label_counter}"
        self.label_counter += 1
        return label

    def normalize_bool(self, register="R1"):
        true_label = self.new_label("bool_true")
        end_label = self.new_label("bool_end")
        self.emit(
            f"    CMP {register} R0",
            "test bool",
        )
        self.emit(f"    BNE {true_label}", "true")
        self.emit(f"    LI {register} 0")
        self.emit(f"    B {end_label}")
        self.emit(f"{true_label}:")
        self.emit(f"    LI {register} 1")
        self.emit(f"{end_label}:")

    # main entry point for code generation, takes the AST and generates assembly code
    def generate(self, ast):
        self.output = []
        self.string_data = []
        self.label_counter = 0
        self.active_loop_counters = set()
        #check if we have program code
        if not isinstance(ast, TranslationUnit):
            raise CodegenError("Expected a TranslationUnit AST")
        # Check that the program defines a main() function 
        # and that it has the correct signature.
        if not any(
            f.name == "main" and not f.is_prototype
            for f in ast.functions
        ):
            raise CodegenError("Program must define main()")

        # Check that all functions have a supported return type.
        for function in ast.functions:
            if (
                function.return_type != "void"
                and not is_supported_type(function.return_type)
            ):
                raise CodegenError(
                    f"Unsupported return type for function: {function.name}"
                )

        self.emit("; Generated by KRCC")
        self.emit("")
        self.emit(".ORG 0x00043000")
        self.emit('#include "tarfs/lib/libc.inc"')
        self.emit("")
        # Generate code for each function in the translation unit.
        for function in ast.functions:
            if function.is_prototype:
                continue
            self.generate_function(function)
            self.emit("")

        self.output.extend(self.string_data)
        return "\n".join(self.output) + "\n"
    # here we emit the function parameters to the stack frame, 
    # as they are passed in registers R1-R4, we need to store 
    # them in the stack frame
    def generate_parameters(self, function):

        if len(function.parameters) > 4:
            raise CodegenError(
                "Currently only 4 register parameters are supported"
            )

        for index, parameter in enumerate(function.parameters):

            if not hasattr(parameter, "symbol"):
                raise CodegenError(
                    f"Parameter '{parameter.name}' has no semantic symbol"
                )

            register = f"R{index + 1}"
            offset = parameter.symbol.stack_offset
            instruction = store_instruction(parameter.var_type)
            self.emit(
                f"    {instruction} {register} [FP {offset:+d}]",
                f"{register} -> '{self.declarator_name(parameter.name, parameter.var_type)}'"
            )


    def generate_function(self, function):
        """
        Standard KR32 function frame.

        Entry:
            SP = valid stack pointer supplied by caller
            LR = return address

        Frame:
            Saved LR and FP
            Saved working registers used by this function
            FP points to the last saved register, or saved FP if none
            [FP - 4] = local variable 1
            [FP - 8] = local variable 2
        """

        # Reset register allocation for this function.
        self.registers.reset()
        # Track the current function for error reporting.
        self.current_function = function

        self.emit(f"{function.name}:")
        self.emit_function_header(function)

        # Save return address and caller's frame pointer.
        self.emit("    PUSH LR")
        self.emit("    PUSH FP")

        # Defer saving working registers until code generation has found
        # the complete set used by this function.
        prologue_save_index = len(self.output)
        self.epilogue_restore_indices = []

        # Establish frame pointer after saving registers.
        self.emit("    MOV FP SP", "set frame pointer to the stack frame base")

        if function.frame_size <= 127:
            self.emit(
                f"    SUB SP SP {function.frame_size}",
                f"reserve {function.frame_size} bytes for local variables",
            )
        else:
            self.registers.mark_used("R12")
            self.emit(
                f"    LI R12 {function.frame_size}",
                "function stack frame size in bytes",
            )
            self.emit(
                "    SUB SP SP R12",
                "reserve stack space for local variables",
            )

        # Store incoming parameters in their stack-frame slots.
        self.generate_parameters(function)
        # Generate code for each statement in the function body.
        for statement in function.body:
            self.generate_statement(statement)
        # A return inside a branch does not guarantee every path returns.
        if function.return_type != "void":
            self.emit("    LI R1 0", "default return")
        self.generate_epilogue()

        used_registers = self.registers.get_used_registers()
        insertions = [
            (
                prologue_save_index,
                [
                    f"    PUSH {register}"
                    for register in used_registers
                ],
            ),
            *[
                (
                    index,
                    [
                        f"    POP {register}"
                        for register in reversed(used_registers)
                    ],
                )
                for index in self.epilogue_restore_indices
            ],
        ]
        for index, instructions in sorted(insertions, reverse=True):
            self.output[index:index] = instructions

    def function_variables(self, function):
        """Return local declarations in source order, including nested blocks."""
        variables = []

        def visit(statements):
            for statement in statements:
                if isinstance(statement, VariableDeclaration):
                    for symbol in getattr(statement, "symbols", []):
                        variables.append(symbol)
                elif isinstance(statement, IfStatement):
                    visit(statement.then_body)
                    if statement.else_body is not None:
                        visit(statement.else_body)
                elif isinstance(statement, (While, DoWhile)):
                    visit(statement.body)

        visit(function.body)
        return variables

    def emit_function_header(self, function):
        """Emit a readable C-oriented summary before the function body."""
        self.emit(";------------------------------")
        self.emit("; args:")
        if function.parameters:
            for parameter in function.parameters:
                self.emit(
                    f"; {self.format_declaration(parameter.var_type, parameter.name)}"
                )
        else:
            self.emit("; none")
        self.emit("; ")
        self.emit("; vars used:")
        variables = self.function_variables(function)
        if variables:
            for symbol in variables:
                if symbol.array_length is None:
                    self.emit(
                        f"; {self.format_declaration(symbol.var_type, symbol.name)}"
                    )
                else:
                    self.emit(
                        f"; {self.format_declaration(symbol.var_type, symbol.name)}"
                        f"[{symbol.array_length}]"
                    )
        else:
            self.emit("; none")
        self.emit(";------------------------------")
        self.emit(f"; returns: {function.return_type}")
        self.emit(";------------------------------")

    @staticmethod
    def declarator_name(name, var_type):
        return "*" * var_type.count(" *") + (name or "")

    @classmethod
    def format_declaration(cls, var_type, name):
        depth = var_type.count(" *")
        base_type = var_type.replace(" *", "")
        return f"{base_type} {'*' * depth}{name}"

    def generate_epilogue(self):

        # Discard local variables and temporary stack allocations.
        self.emit("    MOV SP FP", "release the function's stack frame")

        self.epilogue_restore_indices.append(len(self.output))

        # Restore caller's frame pointer and return address.
        self.emit("    POP FP")
        self.emit("    POP LR")
        self.emit("    RET")

    # statement can be 
    # a variable declaration, assignment, return, print, 
    # while, do-while, or other statement types
    def generate_statement(self, statement):

        if isinstance(statement, VariableDeclaration):
            for symbol, initializer in zip(
                statement.symbols,
                statement.initializers or [],
            ):
                if initializer is None:
                    continue
                self.generate_expression(initializer, "R1")
                if symbol.var_type in ("bool", "const bool"):
                    self.normalize_bool("R1")
                instruction = store_instruction(symbol.var_type)
                self.emit(
                    f"    {instruction} R1 [FP {symbol.stack_offset:+d}]",
                    f"R1 -> '{symbol.name}'",
                )
            return
        # assignments, return statements can be like "x = 5;" or "return x + 1;" and so on
        # also like x = function_call() 
        if isinstance(statement, Assignment):
            self.generate_assignment(statement)
            return
        if isinstance(statement, PointerAssignment):
            self.generate_pointer_assignment(statement)
            return
        if isinstance(statement, ArrayAssignment):
            self.generate_array_assignment(statement)
            return
        # gen return statement, which may have an optional value expression
        # like "return x + 1;" or "return;" and so on
        if isinstance(statement, Return):
            self.generate_return(statement)
            return

        if isinstance(statement, Print):
            self.generate_print(statement)
            return

        if isinstance(statement, CallStatement):
            self.generate_expression(statement.expression)
            return

        if isinstance(statement, IfStatement):
            self.generate_if(statement)
            return

        if isinstance(statement, While):
            self.generate_while(statement)
            return

        if isinstance(statement, DoWhile):
            self.generate_do_while(statement)
            return

        raise CodegenError(
            f"Unsupported statement: {type(statement).__name__}"
        )

    def generate_assignment(self, statement):
        if not hasattr(statement, "symbol"):
            raise CodegenError(
                f"Assignment '{statement.name}' has no semantic symbol"
            )
        # symbol is the semantic symbol for the variable being assigned to, 
        # and it contains the stack offset where the variable is stored
        symbol = statement.symbol
        offset = symbol.stack_offset
        instruction = store_instruction(symbol.var_type)

        self.generate_expression(statement.value, "R1")
        if symbol.var_type in ("bool", "const bool"):
            self.normalize_bool("R1")
        self.emit(
            f"    {instruction} R1 [FP {offset:+d}]",
            (
                f"counter '{statement.name}' <- R1"
                if statement.name in self.active_loop_counters
                else f"R1 -> '{statement.name}'"
            ),
        )

    def generate_pointer_assignment(self, statement):
        try:
            address_register = self.registers.allocate()
        except RegisterAllocationError as error:
            raise CodegenError(str(error)) from error

        try:
            self.generate_expression(statement.pointer, address_register)
            self.generate_expression(statement.value, "R1")
            if statement.pointee_type in ("bool", "const bool"):
                self.normalize_bool("R1")
            instruction = store_instruction(statement.pointee_type)
            self.emit(
                f"    {instruction} R1 [{address_register}]",
                f"R1 -> *{self.short_hint(statement.pointer)}",
            )
        finally:
            self.registers.release(address_register)

    def generate_array_assignment(self, statement):
        try:
            address_register = self.registers.allocate()
        except RegisterAllocationError as error:
            raise CodegenError(str(error)) from error

        try:
            self.generate_array_element_address(
                statement.target,
                address_register,
            )
            self.generate_expression(statement.value, "R1")
            if statement.element_type in ("bool", "const bool"):
                self.normalize_bool("R1")
            instruction = store_instruction(statement.element_type)
            self.emit(
                f"    {instruction} R1 [{address_register}]",
                f"R1 -> {self.short_hint(statement.target)}",
            )
        finally:
            self.registers.release(address_register)

    def generate_array_element_address(self, expression, target):
        base_register = self.registers.allocate()
        try:
            index_register = self.registers.allocate()
        except RegisterAllocationError as error:
            self.registers.release(base_register)
            raise CodegenError(str(error)) from error

        try:
            self.generate_expression(expression.index, index_register)
            self.generate_expression(expression.base, base_register)

            element_size = size_of(expression.result_type)
            if element_size is None:
                raise CodegenError(
                    f"Unsupported array element type: "
                    f"{expression.result_type}"
                )
            if element_size != 1:
                try:
                    scale_register = self.registers.allocate()
                except RegisterAllocationError as error:
                    raise CodegenError(str(error)) from error
                try:
                    self.emit(f"    LI {scale_register} {element_size}")
                    self.emit(
                        f"    MUL {index_register} "
                        f"{index_register} {scale_register}"
                    )
                finally:
                    self.registers.release(scale_register)

            self.emit(
                f"    ADD {base_register} "
                f"{base_register} {index_register}"
            )
            if target != base_register:
                self.emit(f"    MOV {target} {base_register}")
        finally:
            self.registers.release(index_register)
            self.registers.release(base_register)

    def generate_expression(self, expression, target="R1"):

        # print(
        #     "EXPR DEBUG:",
        #     repr(expression),
        #     type(expression),
        #     isinstance(expression, Variable),
        #     isinstance(expression, IntLiteral)
        # )
        # for generate expressions with intliterals like "42"
        if isinstance(expression, IntLiteral):
            self.emit(
                f"    LI {target} {expression.value}",
            )
            return
        if isinstance(expression, CharLiteral):
            self.emit(
                f"    LI {target} {expression.value}",
                self.short_hint(expression),
            )
            return
        if isinstance(expression, BoolLiteral):
            self.emit(
                f"    LI {target} {expression.value}",
                self.short_hint(expression),
            )
            return
        if isinstance(expression, StringLiteral):
            if not expression.value.isascii():
                raise CodegenError(
                    "string literals must contain ASCII text"
                )
            label = f"string_literal_{len(self.string_data)}"
            self.emit(
                f"    LI {target} {label}",
                "string",
            )
            self.string_data.extend([
                "; string literal",
                f"{label}:",
                f"    .ASCIIZ {expression.value!r}",
            ])
            return
        # for generate expressions with variables like "x" or "y"
        # which are essentially references to local variables, 
        # saved on the stack when function is called, we need to 
        # load their values from the stack frame
        if isinstance(expression, Variable):
            if not hasattr(expression, "symbol"):
                raise CodegenError(
                    f"Variable '{expression.name}' has no semantic symbol"
                )
            # each local variable has a place in the stack frame, 
            # and its offset is stored in the symbol 
            offset = expression.symbol.stack_offset
            if expression.symbol.array_length is not None:
                self.emit(
                    f"    LI {target} {offset}",
                    f"&{self.short_hint(expression)}",
                )
                self.emit(
                    f"    ADD {target} FP {target}",
                )
                return
            instruction = load_instruction(expression.symbol.var_type)
            self.emit(
                f"    {instruction} {target} [FP {offset:+d}]",
                f"{target} <- '{expression.name}'",
            )
            return

        if isinstance(expression, ArraySubscript):
            try:
                address_register = self.registers.allocate()
            except RegisterAllocationError as error:
                raise CodegenError(str(error)) from error
            try:
                self.generate_array_element_address(
                    expression,
                    address_register,
                )
                instruction = load_instruction(expression.result_type)
                self.emit(
                    f"    {instruction} {target} [{address_register}]",
                    f"{target} <- {self.short_hint(expression)}",
                )
            finally:
                self.registers.release(address_register)
            return

        if isinstance(expression, AddressOf):
            if isinstance(expression.operand, Variable):
                if not hasattr(expression.operand, "symbol"):
                    raise CodegenError(
                        f"Variable '{expression.operand.name}' has no "
                        "semantic symbol"
                    )

                offset = expression.operand.symbol.stack_offset
                self.emit(
                    f"    LI {target} {offset}",
                    f"&{self.short_hint(expression.operand)}",
                )
                self.emit(
                    f"    ADD {target} FP {target}",
                )
            elif isinstance(expression.operand, ArraySubscript):
                self.generate_array_element_address(
                    expression.operand,
                    target,
                )
            else:
                raise CodegenError(
                    "Address-of requires a variable or array element"
                )
            return

        if isinstance(expression, Dereference):
            try:
                address_register = self.registers.allocate()
            except RegisterAllocationError as error:
                raise CodegenError(str(error)) from error

            try:
                self.generate_expression(
                    expression.operand,
                    address_register,
                )
                instruction = load_instruction(expression.result_type)
                self.emit(
                    f"    {instruction} {target} [{address_register}]",
                    f"{target} <- *{self.short_hint(expression.operand)}",
                )
            finally:
                self.registers.release(address_register)
            return

        if isinstance(expression, UnaryExpression):
            if expression.operator != "!":
                raise CodegenError(
                    f"Unsupported unary operator: {expression.operator}"
                )
            self.generate_expression(expression.operand, target)
            false_label = self.new_label("not_false")
            end_label = self.new_label("not_end")
            self.emit(f"    CMP {target} R0", "test boolean operand")
            self.emit(f"    BEQ {false_label}", "zero becomes true")
            self.emit(f"    LI {target} 0", "nonzero becomes false")
            self.emit(f"    B {end_label}")
            self.emit(f"{false_label}:")
            self.emit(f"    LI {target} 1", "zero becomes true")
            self.emit(f"{end_label}:")
            return

        # the most intetesting part of expression generation is the binary expressions, 
        # like "a + b" or "x * y" and so on
        # to parse and generate code for them, we need to evaluate the left and right operands,
        # use recursion to generate code for them, 
        # by calling left and right expressions 
        # then perform the operation and store the result in the target register
        
        # its based on reading ast generated by the parser, and traversing 
        # it recursively to generate code for each node
        if isinstance(expression, BinaryExpression):

            comparison_branches = {
                "<": "BLT",
                "<=": "BLE",
                ">": "BGT",
                ">=": "BGE",
                "==": "BEQ",
                "!=": "BNE",
            }
            if expression.operator in comparison_branches:
                try:
                    left_register = self.registers.allocate()
                except RegisterAllocationError as error:
                    raise CodegenError(str(error)) from error

                true_label = self.new_label("compare_true")
                end_label = self.new_label("compare_end")
                try:
                    self.generate_expression(expression.left, left_register)
                    self.generate_expression(expression.right, "R1")
                    self.emit(
                        f"    CMP {left_register} R1",
                        f"compare {expression.operator}",
                    )
                    self.emit(
                        f"    {comparison_branches[expression.operator]} "
                        f"{true_label}",
                        "true",
                    )
                    self.emit("    LI R1 0", "false")
                    self.emit(f"    B {end_label}")
                    self.emit(f"{true_label}:")
                    self.emit("    LI R1 1", "true")
                    self.emit(f"{end_label}:")
                    if target != "R1":
                        self.emit(
                            f"    MOV {target} R1",
                            "move comparison result",
                        )
                finally:
                    self.registers.release(left_register)
                return

            if expression.operator in ("&&", "||"):
                true_label = self.new_label("logical_true")
                false_label = self.new_label("logical_false")
                end_label = self.new_label("logical_end")

                self.generate_expression(expression.left, "R1")
                self.emit("    CMP R1 R0", "test left logical operand")

                if expression.operator == "&&":
                    self.emit(f"    BEQ {false_label}", "false")
                    self.generate_expression(expression.right, "R1")
                    self.emit("    CMP R1 R0", "test")
                    self.emit(f"    BEQ {false_label}", "false")
                    self.emit(f"    B {true_label}", "true")
                else:
                    self.emit(f"    BNE {true_label}", "true")
                    self.generate_expression(expression.right, "R1")
                    self.emit("    CMP R1 R0", "test")
                    self.emit(f"    BNE {true_label}", "true")

                self.emit(f"{false_label}:")
                self.emit("    LI R1 0", "false")
                self.emit(f"    B {end_label}")
                self.emit(f"{true_label}:")
                self.emit("    LI R1 1", "true")
                self.emit(f"{end_label}:")
                if target != "R1":
                    self.emit(f"    MOV {target} R1", "move logical result")
                return

            # Map C operators to KR32 instructions.
            operator_map = {
                "+": "ADD",
                "-": "SUB",
                "*": "MUL",
            }

            instruction = operator_map.get(expression.operator)

            if instruction is None:
                raise CodegenError(
                    f"Unsupported binary operator: {expression.operator}"
                )

            # -------------------------------------------------
            # Step 1: Allocate a temporary register.
            #
            # This register will hold the left operand.
            # -------------------------------------------------

            try:
                # at each recursion level, we allocate a temporary 
                # register like R5, R6, R7, R8, R9, R10, R11, R12 
                # as left_register for left operand
                left_register = self.registers.allocate()

            except RegisterAllocationError as error:
                raise CodegenError(str(error)) from error

            try:

                # Evaluate left operand into our temporary register.
                # this recusion does this 
                # lets say we have expression like "a + b * c", 
                # then left operand is "a" and right operand is "b * c"
                # so a is evaluated into left_register, and b * c is evaluated into R1
                self.generate_expression(
                    expression.left,
                    left_register
                )

                # -------------------------------------------------
                # Step 2: Evaluate the right operand.
                #
                # R1 is used as the result register.
                # The left operand remains safe in left_register.
                # -------------------------------------------------
                # recursion evaluates the right part of expression into R1,
                # in this case, it will evaluate "b * c" into R1
                # in second recursion, it will evaluate "b" into left_register and "c" into R1,
                # so we will have left_register = b and R1 = c, then 
                # we will perform the operation "b * c" and store the result in left_register
                self.generate_expression(
                    expression.right,
                    "R1"
                )

                # -------------------------------------------------
                # Step 3: Perform the operation.
                #
                # left_register = left_register OP R1
                # -------------------------------------------------
                # emit happens on lowest recursion level first, so we will have 
                # left_register = b and R1 = c,
                # then we will perform the MUL operation "b * c" and store the result 
                # in left_register, then we will return to the first recursion level, 
                # where left_register = a and R1 and we will perform the operation 
                # "a + (b * c)" and store the result in left_register
                # ! note :
                # so temporary register left_register is used to hold the 
                # intermediate results of the expression evaluation on each recursion level, 
                # and R1 is used to hold the result of the right operand evaluation
                self.emit(
                    f"    {instruction} {left_register} "
                    f"{left_register} R1",
                    f"calculate {expression.operator} expression"
                )

                # –-------------------------------------------------
                # Step 4: Move the result to the requested target.
                # -------------------------------------------------
                # target is the register where the final result of the expression should be stored,
                # if target is not the same as left_register, we need to move the result from
                # left_register to target register, otherwise 
                # we can just leave the result in left_register
                # in other words we provide link between the recursion levels, 
                # so that the final result of the expression evaluation 
                # is stored in the target register
                if target != left_register:
                    self.emit(
                        f"    MOV {target} {left_register}",
                        "result"
                    )

            finally:
                # Release the temporary register.
                # It can now be reused by another expression.
                self.registers.release(left_register)

            return

        # -------------------------------------------------
        # Function call
        #
        # Example:
        #     calculate(10, 20)
        #
        # Generate the call and leave its return value
        # in the requested target register.
        # -------------------------------------------------

        if isinstance(expression, CallExpression):
            self.generate_call(expression, target)
            return

        raise CodegenError(
            f"Unsupported expression: {type(expression).__name__}"
        )

    # generate code for a return statement, which may have an optional value expression
    def generate_return(self, statement):
        # if the return statement has a value, (or value expression too) generate code for it
        if statement.value is not None:
            self.generate_expression(statement.value)
            if getattr(self, "current_function", None) is not None:
                if self.current_function.return_type in ("bool", "const bool"):
                    self.normalize_bool("R1")
        # add epilogue code to restore registers and return to caller
        self.generate_epilogue()
    def generate_call(self, expression, target="R1"):
        """
        Generate code for a function call.

        KR32 ABI:
            R1-R4 = first four arguments
            R1    = return value

        Arguments are evaluated and temporarily pushed
        onto the stack so that evaluating later arguments
        cannot overwrite earlier ones.

        Example:
            calculate(10, 20)

        Generates:
            LI R1 10
            PUSH R1
            LI R1 20
            PUSH R1
            LDW R1 [SP + 4]
            LDW R2 [SP]
            BL calculate
            ADD SP SP 8
        """

        arguments = expression.arguments
        count = len(arguments)

        # Currently only register arguments R1-R4 are supported.
        if count > 4:
            raise CodegenError(
                "Currently only 4 function arguments are supported"
            )

        # -------------------------------------------------
        # Step 1: Evaluate each argument and save it.
        #
        # We push arguments in source order.
        # This protects earlier arguments while evaluating
        # subsequent expressions.
        # -------------------------------------------------

        for argument in arguments:
            self.generate_expression(argument, "R1")

            self.emit("    PUSH R1")

        # -------------------------------------------------
        # Step 2: Load arguments into ABI registers.
        #
        # Because the stack grows downward, the first
        # argument is deepest in the temporary stack area.
        #
        # Example with two arguments:
        #
        #   [SP + 4] = first argument
        #   [SP]     = second argument
        # -------------------------------------------------

        for index in range(count):

            register = f"R{index + 1}"
            offset = (count - 1 - index) * 4

            self.emit(
                f"    LDW {register} [SP + {offset}]",
                f"{register} <- {self.short_hint(arguments[index])}"
            )

        # -------------------------------------------------
        # Step 3: Call the function.
        #
        # BL stores the return address in LR and transfers
        # execution to the function label.
        #
        # The function returns its result in R1.
        # -------------------------------------------------

        self.emit(f"    BL {expression.name}")

        # -------------------------------------------------
        # Step 4: Release temporary argument storage.
        #
        # The callee has returned, so these stack slots
        # are no longer needed.
        # -------------------------------------------------

        if count:
            self.emit(f"    ADD SP SP {count * 4}")

        # -------------------------------------------------
        # Step 5: Move the return value if necessary.
        #
        # The ABI returns values in R1.
        # The expression may have requested another target.
        # -------------------------------------------------

        if target != "R1":
            self.emit(f"    MOV {target} R1")


    
    def generate_print(self, statement):
        value = statement.format_string.value

        if not value.isascii():
            raise CodegenError(
                "printf string literals must contain ASCII text"
            )

        arguments = statement.arguments

        # Initial variadic ABI: R2-R12 = up to 11 arguments.
        if len(arguments) > 11:
            raise CodegenError(
                "printf currently supports up to 11 arguments"
            )

        label = f"printf_string_{len(self.string_data)}"

        # Evaluate each argument and temporarily push its result.
        # This prevents later expressions from overwriting earlier ones.
        for argument in arguments:
            self.generate_expression(argument, "R1")
            self.emit("    PUSH R1")

        # Load arguments into R2-R12.
        # Arguments were pushed in order, so the first is deepest.
        count = len(arguments)

        for i in range(count):
            register = f"R{i + 2}"
            offset = (count - 1 - i) * 4
            if register in self.registers.GENERAL_REGISTERS:
                self.registers.mark_used(register)
            self.emit(
                f"    LDW {register} [SP + {offset}]",
                f"{register} <- {self.short_hint(arguments[i])}",
            )

        # Format string is always the first argument in R1.
        self.emit(f"    LI R1 {label}", "format string")
        self.emit("    BL printf")

        # Release temporary argument storage.
        if count:
            self.emit(f"    ADD SP SP {count * 4}")

        self.string_data.extend([
            "; printf format string",
            f"{label}:",
            f"    .ASCIIZ {value!r}",
        ])


    # while tests the condition before executing the body, so it may not execute at all.
    def generate_while(self, statement):
        start = self.new_label("while_start")
        body = self.new_label("while_body")
        end = self.new_label("while_end")
        candidates = self.expression_variables(statement.condition)
        counters = self.updated_loop_counters(statement.body, candidates)
        annotation = (
            "while "
            f"{self.short_hint(statement.condition, limit=60, quote_variables=False)}"
        )
        self.emit(f"; {annotation}")
        if counters:
            names = ", ".join(sorted(counters))
            self.emit(f"; counter: {names}")
        self.emit(f"{start}:")

        self.generate_condition(
            statement.condition,
            body,
            end,
            condition_hint=self.short_hint(
                statement.condition,
                limit=44,
                quote_variables=False,
            ),
        )

        self.emit(f"{body}:")

        previous_counters = self.active_loop_counters
        self.active_loop_counters = previous_counters | counters
        try:
            for child in statement.body:
                self.generate_statement(child)
        finally:
            self.active_loop_counters = previous_counters

        self.emit(f"    B {start}", "loop")

        self.emit(f"{end}:")

    # do-while tests after executing the body, so it always executes at least once.
    def generate_do_while(self, statement):
        body = self.new_label("do_body")
        end = self.new_label("do_end")

        self.emit(f"{body}:")

        for child in statement.body:
            self.generate_statement(child)

        self.generate_condition(statement.condition, body, end)

        self.emit(f"{end}:")

    def generate_if(self, statement):
        then_label = self.new_label("if_then")
        end_label = self.new_label("if_end")
        else_label = (
            self.new_label("if_else")
            if statement.else_body is not None
            else end_label
        )

        self.generate_condition(statement.condition, then_label, else_label)
        self.emit(f"{then_label}:")
        for child in statement.then_body:
            self.generate_statement(child)

        if statement.else_body is not None:
            self.emit(f"    B {end_label}", "skip the else branch")
            self.emit(f"{else_label}:")
            for child in statement.else_body:
                self.generate_statement(child)

        self.emit(f"{end_label}:")

    def generate_condition(
        self,
        expression,
        true_label,
        false_label,
        condition_hint=None,
    ):

        # ------------------------------------------------
        # Case 1: Comparison expression
        # Example: x < 255
        # ------------------------------------------------
        if isinstance(expression, BinaryExpression):

            op = expression.operator

            branch_map = {
                "<":  "BLT",
                "<=": "BLE",
                ">":  "BGT",
                ">=": "BGE",
                "==": "BEQ",
                "!=": "BNE",
            }

            if op not in branch_map:
                if op not in ("&&", "||"):
                    raise CodegenError(
                        f"Unsupported condition operator: {op}"
                    )
                # Logical expressions generate a 0/1 result, so fall through
                # to the simple-expression check below.
            else:
                # Evaluate left and right operands
                self.generate_expression(expression.left, "R1")
                self.generate_expression(expression.right, "R2")

                # Compare R1 with R2
                self.emit(
                    "    CMP R1 R2",
                    condition_hint or f"compare {op}",
                )

                # Branch according to comparison result
                branch_true = branch_map[op]
                self.emit(
                    f"    {branch_true} {true_label}",
                    "true",
                )
                self.emit(f"    B {false_label}", "false")

                return

        # ------------------------------------------------
        # Case 2: Simple expression
        # Example: while (1)
        # ------------------------------------------------

        self.generate_expression(expression, "R1")

        # Compare expression against zero
        self.emit("    CMP R1 R0", condition_hint or "test condition")

        # Non-zero = true
        self.emit(f"    BNE {true_label}", "true")

        # Zero = false
        self.emit(f"    B {false_label}", "false")

        
