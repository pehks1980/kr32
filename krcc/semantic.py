# semantic.py

from nodes import (
    IntLiteral,
    CharLiteral,
    BoolLiteral,
    StringLiteral,
    Print,
    Return,
    VariableDeclaration,
    Variable,
    AddressOf,
    Dereference,
    UnaryExpression,
    BinaryExpression,
    Assignment,
    PointerAssignment,
    ArrayAssignment,
    ArraySubscript,
    IfStatement,
    While,
    DoWhile,
    CallExpression,
    CallStatement,
)

from symbols import SymbolTable, SymbolError
from c_types import (
    SCALAR_TYPES,
    can_assign,
    is_pointer_type,
    is_supported_type,
    pointee_type,
    pointer_to,
)


class SemanticError(Exception):
    """Raised when the source program violates semantic rules."""
    pass


class SemanticAnalyzer:

    def __init__(self):
        # Create a fresh symbol table for this compilation.
        self.symbols = SymbolTable()
        # Function namespace.
        self.functions = {}
        self.current_return_type = None

    def register_functions(self, translation_unit):
        """
        Register function declarations before analysing any bodies.
        """

        self.functions = {}

        #if there are no functions defined in the translation unit, we raise an error
        if not translation_unit.functions:
            raise SemanticError(
                "translation unit contains no function declarations or definitions"
            )
        # Check declarations for supported signatures and consistency.

        for function in translation_unit.functions:
            if (
                function.return_type != "void"
                and not is_supported_type(function.return_type)
            ):
                raise SemanticError(
                    f"unsupported return type '{function.return_type}' "
                    f"for function '{function.name}'"
                )

            for parameter in function.parameters:
                if not is_supported_type(parameter.var_type):
                    raise SemanticError(
                        f"unsupported parameter type '{parameter.var_type}' "
                        f"in declaration of function '{function.name}'"
                    )

            signature = (
                function.return_type,
                tuple(parameter.var_type for parameter in function.parameters),
            )
            registered = self.functions.get(function.name)
            if registered is None:
                registered = {
                    "signature": signature,
                    "return_type": function.return_type,
                    "parameters": function.parameters,
                    "definition": None,
                }
                self.functions[function.name] = registered
            elif registered["signature"] != signature:
                raise SemanticError(
                    f"conflicting declarations for function "
                    f"'{function.name}'"
                )

            if not function.is_prototype:
                if registered["definition"] is not None:
                    raise SemanticError(
                        f"function '{function.name}' is already defined"
                    )
                registered["definition"] = function
                registered["parameters"] = function.parameters

        # Every executable must have main().
        if (
            "main" not in self.functions
            or self.functions["main"]["definition"] is None
        ):
            raise SemanticError(
                "program must define a 'main' function"
            )
    # we extend the semantic analysis to include function calls, 
    # but for now we will just check 
    # that the function is defined and that the number of 
    # arguments matches the number of parameters
    def analyze(self, translation_unit):
        """
        Analyze all functions in the translation unit.

        Pass 1: Register function definitions.
        Pass 2: Analyze function bodies.
        """

        # PASS 1: Register all functions.
        self.register_functions(translation_unit)

        # PASS 2: Analyze each function independently.
        # we also process the function parameters and add them to the symbol table        
        for function in translation_unit.functions:
            if function.is_prototype:
                continue

            self.symbols.enter_scope()
            previous_return_type = self.current_return_type
            self.current_return_type = function.return_type

            try:
                # Register function parameters as local symbols.
                for parameter in function.parameters:

                    if not is_supported_type(parameter.var_type):
                        raise SemanticError(
                            f"unsupported parameter type "
                            f"'{parameter.var_type}' in function "
                            f"'{function.name}'"
                        )

                    try:
                        symbol = self.symbols.declare(
                            parameter.name,
                            parameter.var_type
                        )

                        # Attach the symbol to the parameter AST node.
                        parameter.symbol = symbol

                    except SymbolError as error:
                        raise SemanticError(str(error)) from error

                # Now parameters are visible inside the function body.
                self.analyze_block(function.body)

            finally:
                self.current_return_type = previous_return_type
                self.symbols.leave_scope()

        return translation_unit

    
    def analyze_block(self, statements):
        """
        Analyze a list of statements in the current scope.

        The function body uses the function scope.
        Nested loop bodies get their own scopes.
        """

        for statement in statements:
            self.analyze_statement(statement)

    def analyze_statement(self, statement):
        """Dispatch semantic analysis based on AST node type."""

        # -------------------------------------------------
        # Variable declaration
        # when a variable is declared, it is added to the symbol table as well
        # on statement.symbols, we store the symbols for each variable declared in this statement
        # Python dataclasses allow these attributes ie (.symbols) to be attached dynamically, 
        # provided your nodes don't use slots=True.
        # -------------------------------------------------

        if isinstance(statement, VariableDeclaration):
            statement.symbols = []
            pointer_declarators = (
                statement.pointer_declarators
                if statement.pointer_declarators is not None
                else [False] * len(statement.names)
            )
            array_sizes = (
                statement.array_sizes
                if statement.array_sizes is not None
                else [None] * len(statement.names)
            )
            initializers = (
                statement.initializers
                if statement.initializers is not None
                else [None] * len(statement.names)
            )

            if (
                len(pointer_declarators) != len(statement.names)
                or len(array_sizes) != len(statement.names)
                or len(initializers) != len(statement.names)
            ):
                raise SemanticError(
                    "variable declaration has inconsistent declarators"
                )

            for name, pointer_depth, array_size in zip(
                statement.names, pointer_declarators, array_sizes
            ):
                try:
                    var_type = statement.var_type
                    for _ in range(pointer_depth):
                        var_type = pointer_to(var_type)
                    if array_size is not None and array_size <= 0:
                        raise SemanticError(
                            f"array '{name}' must have a positive size"
                        )
                    symbol = self.symbols.declare(
                        name, var_type, array_length=array_size
                    )
                    statement.symbols.append(symbol)
                except SymbolError as error:
                    raise SemanticError(str(error)) from error

            for symbol, initializer in zip(statement.symbols, initializers):
                if initializer is None:
                    if symbol.var_type in ("const int", "const char", "const bool"):
                        raise SemanticError(
                            f"const variable '{symbol.name}' must be initialized"
                        )
                    continue

                value_type = self.analyze_expression(initializer)
                null_pointer_constant = (
                    isinstance(initializer, IntLiteral)
                    and initializer.value == 0
                )
                if not can_assign(
                    symbol.var_type,
                    value_type,
                    null_pointer_constant=null_pointer_constant,
                ):
                    raise SemanticError(
                        f"cannot initialize '{symbol.name}' of type "
                        f"'{symbol.var_type}' with '{value_type}'"
                    )

            return

        # -------------------------------------------------
        # Assignment
        # -------------------------------------------------

        if isinstance(statement, Assignment):
            # The destination variable must exist.
            symbol = self.symbols.lookup(statement.name)
            # variable not found - hence its not declared on this scope
            if symbol is None:
                raise SemanticError(
                    f"variable '{statement.name}' is not declared"
                )
            if symbol.array_length is not None:
                raise SemanticError(
                    f"array '{statement.name}' is not assignable"
                )
            if symbol.var_type in ("const int", "const char", "const bool"):
                raise SemanticError(
                    f"cannot assign to const variable '{statement.name}'"
                )
            # Retain the symbol for the destination variable in the assignment statement.
            statement.symbol = symbol
            # Check all variables used in the expression.
            value_type = self.analyze_expression(statement.value)
            null_pointer_constant = (
                isinstance(statement.value, IntLiteral)
                and statement.value.value == 0
            )
            if not can_assign(
                symbol.var_type,
                value_type,
                null_pointer_constant=null_pointer_constant,
            ):
                raise SemanticError(
                    f"cannot assign '{value_type}' to variable "
                    f"'{statement.name}' of type '{symbol.var_type}'"
                )

            return

        if isinstance(statement, PointerAssignment):
            pointer_type = self.analyze_expression(statement.pointer)
            target_type = pointee_type(pointer_type)
            if target_type is None:
                raise SemanticError(
                    f"cannot dereference expression of type '{pointer_type}'"
                )
            if target_type in ("const int", "const char", "const bool"):
                raise SemanticError(
                    "cannot assign through a pointer to const data"
                )

            value_type = self.analyze_expression(statement.value)
            null_pointer_constant = (
                isinstance(statement.value, IntLiteral)
                and statement.value.value == 0
            )
            if not can_assign(
                target_type,
                value_type,
                null_pointer_constant=null_pointer_constant,
            ):
                raise SemanticError(
                    f"cannot store value of type '{value_type}' through "
                    f"a '{pointer_type}'"
                )

            statement.pointee_type = target_type
            return

        if isinstance(statement, ArrayAssignment):
            target_type = self.analyze_expression(statement.target)
            if target_type in ("const int", "const char", "const bool"):
                raise SemanticError(
                    "cannot assign to a const array element"
                )
            value_type = self.analyze_expression(statement.value)
            null_pointer_constant = (
                isinstance(statement.value, IntLiteral)
                and statement.value.value == 0
            )
            if not can_assign(
                target_type,
                value_type,
                null_pointer_constant=null_pointer_constant,
            ):
                raise SemanticError(
                    f"cannot assign '{value_type}' to array element of "
                    f"type '{target_type}'"
                )
            statement.element_type = target_type
            return

        # -------------------------------------------------
        # If statement
        # -------------------------------------------------
        if isinstance(statement, IfStatement):
            self.analyze_expression(statement.condition)

            for body in (statement.then_body, statement.else_body):
                if body is None:
                    continue
                self.symbols.enter_scope()
                try:
                    self.analyze_block(body)
                finally:
                    self.symbols.leave_scope()

            return

        # -------------------------------------------------
        # While loop
        # -------------------------------------------------
        if isinstance(statement, While):

            # Check variables used by the condition.
            self.analyze_expression(statement.condition)

            # The loop body has a nested scope.
            self.symbols.enter_scope()

            try:
                self.analyze_block(statement.body)
            finally:
                self.symbols.leave_scope()

            return

        # -------------------------------------------------
        # Do-while loop
        # -------------------------------------------------
        if isinstance(statement, DoWhile):

            # The body executes in its own scope.
            self.symbols.enter_scope()

            try:
                self.analyze_block(statement.body)
            finally:
                self.symbols.leave_scope()

            # The condition is checked after the body.
            # It can reference variables visible outside
            # the loop body, but not its local declarations.
            self.analyze_expression(statement.condition)

            return

        # -------------------------------------------------
        # Print statement
        # -------------------------------------------------
        if isinstance(statement, Print):

            for argument in statement.arguments:
                self.analyze_expression(argument)

            return

        if isinstance(statement, CallStatement):
            self.analyze_expression(statement.expression)
            return

        # -------------------------------------------------
        # Return statement
        # -------------------------------------------------
        if isinstance(statement, Return):
            if self.current_return_type == "void":
                if statement.value is not None:
                    raise SemanticError(
                        "void function cannot return a value"
                    )
                return

            if statement.value is None:
                raise SemanticError(
                    f"function returning '{self.current_return_type}' "
                    "requires a value"
                )

            value_type = self.analyze_expression(statement.value)
            null_pointer_constant = (
                isinstance(statement.value, IntLiteral)
                and statement.value.value == 0
            )
            if not can_assign(
                self.current_return_type,
                value_type,
                null_pointer_constant=null_pointer_constant,
            ):
                raise SemanticError(
                    f"function return requires '{self.current_return_type}', "
                    f"got '{value_type}'"
                )
            return

        raise SemanticError(
            f"unsupported AST statement: {type(statement).__name__}"
        )

    def analyze_expression(self, expression):
        """
        Recursively inspect an expression.

        Every variable reference must resolve to a declaration.
        """

        # Integer constants do not reference symbols.
        if isinstance(expression, IntLiteral):
            return "int"

        if isinstance(expression, CharLiteral):
            return "int"

        if isinstance(expression, BoolLiteral):
            return "bool"

        # String literals do not reference symbols.
        if isinstance(expression, StringLiteral):
            return "const char *"

        # Variable reference.
        if isinstance(expression, Variable):

            symbol = self.symbols.lookup(expression.name)

            if symbol is None:
                raise SemanticError(
                    f"variable '{expression.name}' is not declared"
                )
            # Retain the symbol for the variable reference in the AST node.
            expression.symbol = symbol
            if symbol.array_length is not None:
                return pointer_to(symbol.var_type)
            return symbol.var_type

        if isinstance(expression, AddressOf):
            operand_type = self.analyze_expression(expression.operand)
            if isinstance(expression.operand, Variable):
                if expression.operand.symbol.array_length is not None:
                    raise SemanticError("address-of an array is not supported")
            elif not isinstance(expression.operand, ArraySubscript):
                raise SemanticError(
                    "address-of requires a variable or array element"
                )
            if not is_supported_type(operand_type):
                raise SemanticError(
                    f"address-of is not supported for type '{operand_type}'"
                )
            return pointer_to(operand_type)

        if isinstance(expression, Dereference):
            operand_type = self.analyze_expression(expression.operand)
            target_type = pointee_type(operand_type)
            if target_type is None:
                raise SemanticError(
                    f"cannot dereference expression of type '{operand_type}'"
                )
            expression.result_type = target_type
            return target_type

        if isinstance(expression, UnaryExpression):
            operand_type = self.analyze_expression(expression.operand)
            if operand_type not in SCALAR_TYPES:
                raise SemanticError(
                    f"operator '!' requires a scalar operand, "
                    f"got '{operand_type}'"
                )
            return "int"

        if isinstance(expression, ArraySubscript):
            base_type = self.analyze_expression(expression.base)
            index_type = self.analyze_expression(expression.index)
            target_type = pointee_type(base_type)
            if target_type is None:
                raise SemanticError(
                    f"cannot subscript expression of type '{base_type}'"
                )
            if index_type not in SCALAR_TYPES:
                raise SemanticError(
                    f"array index must be an integer, got '{index_type}'"
                )
            expression.result_type = target_type
            return target_type

        # Binary expression.
        if isinstance(expression, BinaryExpression):

            left_type = self.analyze_expression(expression.left)
            right_type = self.analyze_expression(expression.right)

            if expression.operator in ("==", "!="):
                compatible_types = (
                    left_type in SCALAR_TYPES
                    and right_type in SCALAR_TYPES
                ) or (
                    left_type == right_type
                    and is_pointer_type(left_type)
                )
                left_is_null = (
                    is_pointer_type(left_type)
                    and isinstance(expression.right, IntLiteral)
                    and expression.right.value == 0
                )
                right_is_null = (
                    is_pointer_type(right_type)
                    and isinstance(expression.left, IntLiteral)
                    and expression.left.value == 0
                )
                if compatible_types or left_is_null or right_is_null:
                    return "int"
                raise SemanticError(
                    f"cannot compare '{left_type}' and '{right_type}'"
                )

            if left_type not in SCALAR_TYPES or right_type not in SCALAR_TYPES:
                raise SemanticError(
                    "pointer arithmetic and mixed-type expressions "
                    "are not supported"
                )

            return "int"

        # -------------------------------------------------
        # Function call
        #
        # Example:
        #     calculate(10, 20)
        #
        # Check that:
        #   1. The function has been defined.
        #   2. The number of arguments is correct.
        #   3. Every argument is a valid expression.
        # -------------------------------------------------
        if isinstance(expression, CallExpression):

            # Look up the function in the function registry.
            function = self.functions.get(expression.name)

            # The function must have been defined.
            if function is None:
                raise SemanticError(
                    f"function '{expression.name}' is not defined"
                )

            # Get the parameters declared by the function.
            parameters = function["parameters"]

            # Check that the caller supplied the correct
            # number of arguments.
            if len(expression.arguments) != len(parameters):
                raise SemanticError(
                    f"function '{expression.name}' expects "
                    f"{len(parameters)} argument(s), "
                    f"got {len(expression.arguments)}"
                )

            # Recursively analyse every argument.
            #
            # This is important because arguments can themselves
            # contain variables, binary expressions or function calls.
            for index, (argument, parameter) in enumerate(
                zip(expression.arguments, parameters), start=1
            ):
                argument_type = self.analyze_expression(argument)
                null_pointer_constant = (
                    isinstance(argument, IntLiteral)
                    and argument.value == 0
                )
                if not can_assign(
                    parameter.var_type,
                    argument_type,
                    null_pointer_constant=null_pointer_constant,
                ):
                    raise SemanticError(
                        f"argument for parameter "
                        f"'{parameter.name or index}' of "
                        f"function '{expression.name}' must have type "
                        f"'{parameter.var_type}', got '{argument_type}'"
                    )

            # Attach the function definition to the AST node.
            # Code generation can use this information later.
            expression.function = function["definition"]

            return function["return_type"]


        
        raise SemanticError(
            f"unsupported AST expression: {type(expression).__name__}"
        )