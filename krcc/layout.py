
from nodes import (
    VariableDeclaration,
    While,
    DoWhile,
    Assignment,
    Print,
    Return,
    BinaryExpression,
    Variable,
    AddressOf,
    Dereference,
    ArraySubscript,
    PointerAssignment,
    ArrayAssignment,
    IfStatement,
    CallExpression,
    CallStatement,
    UnaryExpression,
)
from c_types import alignment_of, size_of


class LayoutError(Exception):
    pass


class StorageLayout:
    """
    Assigns stack-frame offsets to local variables.

    KR32 stack convention:
        - Stack grows downward.
        - SP decreases when allocating memory.
        - FP is the stable reference for local variables.
        - Local variables use negative FP-relative offsets.

    Current supported types:
        char = 1 byte
        int and pointers = 4 bytes
    """

    def __init__(self):
        self.offset = 0
        self.allocated_symbols = set()

    # layout_parameters assigns stack offsets to function parameters.
    def layout_parameters(self, function):

        for parameter in function.parameters:

            if not hasattr(parameter, "symbol"):
                raise LayoutError(
                    f"Parameter '{parameter.name}' has no semantic "
                    "symbol information. Run semantic analysis first."
                )
            # get the symbol for the parameter for function parameters, 
            # we use the symbol table to get the symbol for the parameter
            symbol = parameter.symbol
            # Avoid allocating the same symbol twice.
            symbol_id = id(symbol)
            # If the symbol has already been allocated, we skip it.
            if symbol_id in self.allocated_symbols:
                continue
            # Get the size of the parameter type.
            # If the type is not supported, raise a LayoutError.
            size = size_of(symbol.var_type)

            if size is None:
                raise LayoutError(
                    f"Unsupported parameter type: {symbol.var_type}"
                )
            # Update the offset by adding the size of the parameter.
            self.allocate_symbol(symbol, size)


    def layout(self, translation_unit):
        """
        Calculate storage layout for every function.
        """

        for function in translation_unit.functions:
            if function.is_prototype:
                continue

            self.offset = 0
            self.allocated_symbols = set()

            # Parameters occupy the first slots in the stack frame.
            # like FP - 4, FP - 8, etc.
            self.layout_parameters(function)
            # like FP - 12, FP - 16, etc.
            # Local variables follow parameters.
            self.layout_block(function.body)

            # Round frame size up to 4-byte alignment.
            frame_size = (self.offset + 3) & ~3

            function.frame_size = frame_size

        return translation_unit

    def layout_block(self, statements):
        for statement in statements:
            self.layout_statement(statement)

    def layout_statement(self, statement):

        if isinstance(statement, VariableDeclaration):
            self.layout_declaration(statement)
            for initializer in statement.initializers or []:
                if initializer is not None:
                    self.layout_expression(initializer)
            return

        if isinstance(statement, IfStatement):
            self.layout_block(statement.then_body)
            if statement.else_body is not None:
                self.layout_block(statement.else_body)
            return

        if isinstance(statement, While):
            self.layout_block(statement.body)
            return

        if isinstance(statement, DoWhile):
            self.layout_block(statement.body)
            return

        if isinstance(statement, Assignment):
            self.layout_expression(statement.value)
            return

        if isinstance(statement, PointerAssignment):
            self.layout_expression(statement.pointer)
            self.layout_expression(statement.value)
            return

        if isinstance(statement, ArrayAssignment):
            self.layout_expression(statement.target)
            self.layout_expression(statement.value)
            return

        if isinstance(statement, Print):
            for argument in statement.arguments:
                self.layout_expression(argument)
            return

        if isinstance(statement, Return):
            if statement.value is not None:
                self.layout_expression(statement.value)
            return

        if isinstance(statement, CallStatement):
            self.layout_expression(statement.expression)
            return

        raise LayoutError(
            f"Unsupported statement: {type(statement).__name__}"
        )

    def layout_declaration(self, declaration):

        if not hasattr(declaration, "symbols"):
            raise LayoutError(
                "Declaration has no semantic symbol information. "
                "Run semantic analysis first."
            )

        for symbol in declaration.symbols:

            # Avoid allocating the same symbol twice.
            symbol_id = id(symbol)

            if symbol_id in self.allocated_symbols:
                continue

            element_size = size_of(symbol.var_type)

            if element_size is None:
                raise LayoutError(
                    f"Unsupported variable type: {symbol.var_type}"
                )

            size = element_size
            if symbol.array_length is not None:
                size *= symbol.array_length

            self.allocate_symbol(symbol, size)

    def allocate_symbol(self, symbol, size):
        alignment = alignment_of(symbol.var_type)
        if alignment is None:
            raise LayoutError(
                f"Unsupported variable type: {symbol.var_type}"
            )

        self.offset = (
            self.offset + alignment - 1
        ) & ~(alignment - 1)
        self.offset += size
        symbol.stack_offset = -self.offset
        self.allocated_symbols.add(id(symbol))

    def layout_expression(self, expression):

        if isinstance(expression, (Variable,)):
            return

        if isinstance(
            expression, (AddressOf, Dereference)
        ):
            self.layout_expression(expression.operand)
            return

        if isinstance(expression, UnaryExpression):
            self.layout_expression(expression.operand)
            return

        if isinstance(expression, ArraySubscript):
            self.layout_expression(expression.base)
            self.layout_expression(expression.index)
            return

        if isinstance(expression, BinaryExpression):
            self.layout_expression(expression.left)
            self.layout_expression(expression.right)
            return

        if isinstance(expression, CallExpression):
            for argument in expression.arguments:
                self.layout_expression(argument)
            return
