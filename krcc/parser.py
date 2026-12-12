from nodes import (
    IntLiteral,
    CharLiteral,
    BoolLiteral,
    Print,
    Return,
    StringLiteral,
    Function,
    Parameter,
    TranslationUnit,
    VariableDeclaration,
    Variable,
    AddressOf,  # &
    Dereference, # *
    UnaryExpression,
    Assignment,
    PointerAssignment, # =
    ArrayAssignment,
    ArraySubscript,
    BinaryExpression,
    IfStatement,
    While,
    DoWhile,
    CallExpression,
    CallStatement,
)
from c_types import pointer_to


# Parser-specific exception.
# We keep syntax errors separate from lexical errors.
class ParserError(Exception):
    pass


class Parser:
    def __init__(self, tokens):
        # Tokens produced by our lexer.
        self.tokens = tokens

        # Index of the token currently being examined.
        self.pos = 0

    def current(self):
        # Return the current token without consuming it.
        return self.tokens[self.pos]

    def advance(self):
        # Consume the current token and move to the next one.
        token = self.current()

        # Do not move beyond EOF.
        if token.kind != "EOF":
            self.pos += 1

        return token

    def expect(self, kind, value=None):
        """
        Require the current token to have a particular kind
        and optionally a particular value.

        For example:
            expect("KEYWORD", "int")
            expect("PUNCT", ";")
            expect("IDENT")
        """

        token = self.current()

        # First check the token category.
        if token.kind != kind:
            raise ParserError(
                f"{token.line}:{token.column}: "
                f"expected {kind}, got {token.kind} ({token.value!r})"
            )

        # If a specific value was requested, check that too.
        if value is not None and token.value != value:
            raise ParserError(
                f"{token.line}:{token.column}: "
                f"expected {value!r}, got {token.value!r}"
            )

        # The token matches. Consume it and return it.
        return self.advance()

    def parse_integer(self, token):
        # Convert the original spelling into a Python integer.
        #
        # Decimal:     "42"   -> 42
        # Hexadecimal: "0x2A" -> 42
        #
        # We handle the formats explicitly so that decimal
        # numbers are always interpreted as decimal.
        if token.value.lower().startswith("0x"):
            return int(token.value, 16)

        return int(token.value, 10)

    
    def parse_translation_unit(self):
        """
        Parse the complete source file.

        Grammar:
            translation_unit := function_declaration+

        A translation unit contains function declarations and definitions.
        """

        functions = []

        # Parse functions until we reach the end of the file.
        while self.current().kind != "EOF":
            functions.append(self.parse_function())

        # Require at least one function definition.
        # its needed for the program to be valid, otherwise 
        # we will have a program with no entry point. 
        if not functions:
            token = self.current()
            raise ParserError(
                f"{token.line}:{token.column}: "
                "expected at least one function declaration or definition"
            )

        self.expect("EOF")

        return TranslationUnit(functions=functions)

    def parse_function(self):
        """
        Grammar:

            function :=
                ("void" | scalar_type "*"*) IDENT
                "(" parameter_list ")"
                (";" | block)

            parameter_list :=
                "void"
                | parameter ("," parameter)*

            parameter :=
                scalar_type "*"* [IDENT]

            scalar_type := ["const"] ("int" | "char" | "bool")
        """

        # Function return type.
        if (
            self.current().kind == "KEYWORD"
            and self.current().value == "void"
        ):
            return_type = self.advance().value
        else:
            return_type = self.parse_scalar_type()
            while (
                self.current().kind == "OP"
                and self.current().value == "*"
            ):
                self.advance()
                return_type = pointer_to(return_type)

        # Function name.
        name = self.expect("IDENT").value

        # Opening parenthesis.
        self.expect("PUNCT", "(")

        parameters = []

        # Handle main(void) or other zero-parameter functions.
        if (
            self.current().kind == "KEYWORD"
            and self.current().value == "void"
        ):
            self.advance()

        else:
            # Parse one or more typed parameters.
            while True:
                param_type = self.parse_scalar_type()
                while (
                    self.current().kind == "OP"
                    and self.current().value == "*"
                ):
                    self.advance()
                    param_type = pointer_to(param_type)

                param_name = None
                if self.current().kind == "IDENT":
                    param_name = self.advance().value
                # add the parameter to the list of parameters, with its type and name.
                parameters.append(
                    Parameter(
                        var_type=param_type,
                        name=param_name,
                    )
                )

                # No comma means the parameter list is finished.
                if not (
                    self.current().kind == "PUNCT"
                    and self.current().value == ","
                ):
                    break
                # to next parameter, we consume the comma and continue parsing the next parameter.
                self.advance()

        # Closing parenthesis.
        self.expect("PUNCT", ")")

        is_prototype = (
            self.current().kind == "PUNCT"
            and self.current().value == ";"
        )
        if is_prototype:
            self.advance()
            body = []
        else:
            unnamed = [
                parameter
                for parameter in parameters
                if parameter.name is None
            ]
            if unnamed:
                token = self.current()
                raise ParserError(
                    f"{token.line}:{token.column}: function definition "
                    "parameters must have names"
                )
            body = self.parse_block()

        # at the end we construct and return a Function AST node 
        # with the parsed return type, name, parameters, and body.
        return Function(
            return_type=return_type,
            name=name,
            parameters=parameters,
            body=body,
            is_prototype=is_prototype,
        )


    def parse_block(self):
        """
        Grammar:
            block := "{" statement* "}"
        """

        self.expect("PUNCT", "{")

        statements = []
        while not (
            self.current().kind == "PUNCT"
            and self.current().value == "}"
        ):
            if self.current().kind == "EOF":
                token = self.current()
                raise ParserError(
                    f"{token.line}:{token.column}: expected '}}' before end of file"
                )
            statements.append(self.parse_statement())

        self.expect("PUNCT", "}")

        return statements

    def parse_statement(self):
        token = self.current()

        # Variable declaration: int x, y, z;
        if token.kind == "KEYWORD" and token.value in (
            "int",
            "char",
            "bool",
            "const",
        ):
            return self.parse_variable_declaration()
        
        # Return statement
        if token.kind == "KEYWORD" and token.value == "return":
            return self.parse_return_statement()

        # If statement
        if token.kind == "KEYWORD" and token.value == "if":
            return self.parse_if_statement()

         # Normal while loop.
        if token.kind == "KEYWORD" and token.value == "while":
            return self.parse_while_statement()

        # Do-while loop.
        if token.kind == "KEYWORD" and token.value == "do":
            return self.parse_do_while_statement()
        
        # printf statement
        if token.kind == "IDENT" and token.value == "printf":
            return self.parse_printf_statement()

         # -------------------------------------------------
        # Assignment statement
        #
        # An identifier at the beginning of a statement
        # currently represents an assignment.
        #
        # Example:
        #     x = 100;
        # -------------------------------------------------
        if token.kind == "IDENT":
            if (
                self.pos + 1 < len(self.tokens)
                and self.tokens[self.pos + 1].kind == "PUNCT"
                and self.tokens[self.pos + 1].value == "("
            ):
                return self.parse_call_statement()
            if (
                self.pos + 1 < len(self.tokens)
                and self.tokens[self.pos + 1].kind == "PUNCT"
                and self.tokens[self.pos + 1].value == "["
            ):
                return self.parse_array_assignment()
            return self.parse_assignment()
        # for pointer assignment, we check if the current token is an operator 
        # and its value is "*", which indicates a pointer assignment.
        if token.kind == "OP" and token.value == "*":
            return self.parse_pointer_assignment()
        
        # error in statement
        raise ParserError(
            f"{token.line}:{token.column}: unsupported statement "
            f"starting with {token.value!r}"
        )

    def parse_call_statement(self):
        expression = self.parse_primary()
        if not isinstance(expression, CallExpression):
            token = self.current()
            raise ParserError(
                f"{token.line}:{token.column}: expected function call"
            )
        self.expect("PUNCT", ";")
        return CallStatement(expression=expression)
    # for if statement parse
    def parse_if_statement(self):
        """Parse an if statement with an optional else branch."""
        self.expect("KEYWORD", "if")
        self.expect("PUNCT", "(")
        condition = self.parse_expression()
        self.expect("PUNCT", ")")

        then_body = self.parse_statement_body()
        else_body = None
        if self.current().kind == "KEYWORD" and self.current().value == "else":
            self.advance()
            else_body = self.parse_statement_body()
        # Construct and return the IfStatement AST node with 
        # the parsed condition, then_body, and else_body.
        return IfStatement(
            condition=condition,
            then_body=then_body,
            else_body=else_body,
        )

    def parse_statement_body(self):
        if self.current().kind == "PUNCT" and self.current().value == "{":
            return self.parse_block()
        return [self.parse_statement()]

    def parse_printf_statement(self):
        """
        Parse a printf statement.

        Grammar:
            printf_statement :=
                "printf" "(" STRING ("," expression)* ")" ";"

        Examples:
            printf("Hello\n");
            printf("%d\n", x);
            printf("%d + %d = %d\n", x, y, x + y);

        The first argument must be a string literal.
        Additional arguments are parsed as expressions.
        """

        # -------------------------------------------------
        # Consume the printf identifier and opening
        # parenthesis.
        #
        # Example:
        #     printf(
        #            ^
        # -------------------------------------------------
        self.expect("IDENT", "printf")
        self.expect("PUNCT", "(")

        # -------------------------------------------------
        # The first argument must be a string literal.
        #
        # Example:
        #     printf("%d\n", x);
        #             ^^^^^
        #
        # The lexer has already decoded escape sequences
        # such as \n and \t.
        # -------------------------------------------------
        format_value = self.expect("STRING").value

        format_string = StringLiteral(
            value=format_value
        )

        # Store additional arguments in a list.
        arguments = []

        # -------------------------------------------------
        # Parse optional additional arguments.
        #
        # Each argument is a complete expression.
        #
        # Examples:
        #     x
        #     x + y
        #     (x * 2)
        #
        # The comma separates arguments. It is not part
        # of the expression itself.
        # -------------------------------------------------
        while (
            self.current().kind == "PUNCT"
            and self.current().value == ","
        ):
            # Consume the comma.
            self.advance()

            # Parse the next argument expression.
            arguments.append(
                self.parse_expression()
            )

        # Closing parenthesis.
        self.expect("PUNCT", ")")

        # Every printf statement ends with a semicolon.
        self.expect("PUNCT", ";")

        # Construct the Print AST node.
        return Print(
            format_string=format_string,
            arguments=arguments,
        )

    def parse_return_statement(self):
        """
        Grammar:
            return_statement := "return" expression ";"
        """

        self.expect("KEYWORD", "return")

        value = None
        if not (
            self.current().kind == "PUNCT"
            and self.current().value == ";"
        ):
            value = self.parse_expression()

        # Every return statement must end with a semicolon.
        self.expect("PUNCT", ";")

        # Construct the AST nodes.
        return Return(value=value)

    def parse_variable_declaration(self):
        """
        Grammar:
            variable_declaration :=
                scalar_type declarator ("," declarator)* ";"
            declarator := "*"* IDENT ["[" INT "]"] ["=" expression]
            scalar_type := ["const"] ("int" | "char")

        Examples:
            int x;
            char c, *pointer;
            int x, y, z;
            char line[128];
            char *arguments[8];
            const char *command = "quit";
        """

        var_type = self.parse_scalar_type()

        names = []
        pointer_declarators = []
        array_sizes = []
        initializers = []

        while True:
            pointer_depth = 0
            while (
                self.current().kind == "OP"
                and self.current().value == "*"
            ):
                self.advance()
                pointer_depth += 1

            names.append(self.expect("IDENT").value)
            pointer_declarators.append(pointer_depth)
            array_size = None
            if (
                self.current().kind == "PUNCT"
                and self.current().value == "["
            ):
                self.advance()
                size_token = self.expect("INT")
                array_size = self.parse_integer(size_token)
                if array_size <= 0:
                    raise ParserError(
                        f"{size_token.line}:{size_token.column}: "
                        "array size must be a positive integer literal"
                    )
                self.expect("PUNCT", "]")
            array_sizes.append(array_size)

            initializer = None
            if self.current().kind == "OP" and self.current().value == "=":
                self.advance()
                if array_size is not None:
                    token = self.current()
                    raise ParserError(
                        f"{token.line}:{token.column}: "
                        "array initializers are not supported"
                    )
                initializer = self.parse_expression()
            initializers.append(initializer)

            if not (
                self.current().kind == "PUNCT"
                and self.current().value == ","
            ):
                break

            self.advance()

        self.expect("PUNCT", ";")
        # constructing
        return VariableDeclaration(
            var_type=var_type,
            names=names,
            pointer_declarators=pointer_declarators,
            array_sizes=array_sizes,
            initializers=initializers,
        )

    def parse_scalar_type(self):
        is_const = (
            self.current().kind == "KEYWORD"
            and self.current().value == "const"
        )
        if is_const:
            self.advance()

        token = self.current()
        if token.kind != "KEYWORD" or token.value not in ("int", "char", "bool"):
            raise ParserError(
                f"{token.line}:{token.column}: expected 'int', 'char', or 'bool', "
                f"got {token.value!r}"
            )
        scalar_type = self.advance().value
        if is_const:
            return f"const {scalar_type}"
        return scalar_type


    # parse variable assignment statement and function call statement
    def parse_primary(self):
        """
        Parse a primary expression.

        Grammar:
            primary := INT
                    | CHAR
                    | STRING
                    | IDENT
                    | IDENT "(" arguments ")"
                    | "(" expression ")"

            arguments := expression ("," expression)*

        Primary expressions are the basic building blocks
        of larger expressions.

        Examples:
            42
            "quit"
            x
            (x + y)
            calculate(10, 20)
            get_value()

        Integer literals become IntLiteral AST nodes.
        String literals become StringLiteral AST nodes.
        Variable names become Variable AST nodes.
        Function calls become CallExpression AST nodes.
        Parentheses contain another complete expression.
        """

        # Examine the current token without consuming it.
        token = self.current()

        # -------------------------------------------------
        # Integer literal
        #
        # Example:
        #     42
        #
        # Convert the token's textual representation into
        # a Python integer and create an IntLiteral node.
        # -------------------------------------------------
        if token.kind == "INT":
            self.advance()

            return IntLiteral(
                value=self.parse_integer(token)
            )

        if token.kind == "CHAR":
            self.advance()
            return CharLiteral(value=ord(token.value))

        if token.kind == "KEYWORD" and token.value in ("true", "false"):
            self.advance()
            return BoolLiteral(value=1 if token.value == "true" else 0)

        if token.kind == "STRING":
            self.advance()
            return StringLiteral(value=token.value)

        # -------------------------------------------------
        # Variable reference OR function call
        #
        # Examples:
        #     x
        #     calculate(10, 20)
        #     get_value()
        #
        # An identifier followed by '(' is a function call.
        # Otherwise, it is a variable reference.
        #
        # The parser only builds the AST here. Semantic
        # analysis will later check whether the function
        # exists and whether the arguments are valid.
        # -------------------------------------------------
        if token.kind == "IDENT":
            name = self.advance().value

            # Is the identifier followed by an opening
            # parenthesis? If so, this is a function call.
            if (
                self.current().kind == "PUNCT"
                and self.current().value == "("
            ):
                # Consume '('.
                self.advance()

                arguments = []

                # An immediate ')' means there are no arguments.
                #
                # Example:
                #     get_value()
                if not (
                    self.current().kind == "PUNCT"
                    and self.current().value == ")"
                ):
                    # Parse the first argument.
                    #
                    # parse_expression() allows arguments to be
                    # expressions, not just simple literals.
                    #
                    # Example:
                    #     calculate(10 + 2, 20)
                    arguments.append(self.parse_expression())

                    # Parse any additional comma-separated arguments.
                    #
                    # Example:
                    #     calculate(10, 20, 30)
                    while (
                        self.current().kind == "PUNCT"
                        and self.current().value == ","
                    ):
                        self.advance()  # consume ','

                        arguments.append(self.parse_expression())

                # Every function call must end with ')'.
                self.expect("PUNCT", ")")

                # Build a function-call AST node.
                return CallExpression(
                    name=name,
                    arguments=arguments
                )

            # No '(' after the identifier means it is
            # an ordinary variable reference.
            return Variable(
                name=name
            )

        # -------------------------------------------------
        # Parenthesized expression
        #
        # Example:
        #     (x + y) * 2
        #
        # Parentheses override normal operator precedence.
        # Parse the expression inside them recursively.
        # -------------------------------------------------
        if token.kind == "PUNCT" and token.value == "(":
            self.advance()

            expression = self.parse_expression()

            # A closing parenthesis must follow the expression.
            self.expect("PUNCT", ")")

            return expression

        # -------------------------------------------------
        # No valid primary expression was found.
        #
        # Report the exact source position to help identify
        # the syntax error.
        # -------------------------------------------------
        raise ParserError(
            f"{token.line}:{token.column}: expected expression, "
            f"got {token.value!r}"
        )


    def get_precedence(self, operator):
        """
        Return the precedence level of a binary operator.

        Higher values bind more tightly.

        Comparison operators have lower precedence than
        arithmetic operators.

        Example:
            x + 2 < y * 3

        Is interpreted as:
            (x + 2) < (y * 3)
        """

        precedence = {
            # Logical operators
            "||": 2,
            "&&": 3,

            # Comparison operators
            "<": 5,
            ">": 5,
            "<=": 5,
            ">=": 5,
            "==": 5,
            "!=": 5,

            # Addition and subtraction
            "+": 10,
            "-": 10,

            # Multiplication, division and modulo
            "*": 20,
            "/": 20,
            "%": 20,
        }

        return precedence.get(operator, -1)

        
    def parse_assignment(self):
        """
        Parse a variable assignment statement.

        Grammar:
            assignment := IDENT "=" expression ";"

        Examples:
            x = 10;
            y = x + 5;
            z = (x + y) * 2;

        The expression on the right-hand side may contain
        literals, variables, operators and parentheses.

        Note:
            This initial implementation supports simple
            assignments only. It does not yet support
            compound assignments such as += or -=.
        """

        # -------------------------------------------------
        # Read the destination variable name.
        #
        # Example:
        #     x = 10;
        #     ^
        # -------------------------------------------------
        name = self.expect("IDENT").value

        # Assignment operator.
        self.expect("OP", "=")

        # -------------------------------------------------
        # Parse the complete right-hand-side expression.
        #
        # This is important: we do not simply read one
        # token after "=".
        #
        # For example:
        #     z = x + y * 2;
        #
        # parse_expression() builds the entire expression
        # tree, respecting operator precedence.
        # -------------------------------------------------
        value = self.parse_expression()

        # Every assignment statement must end with ';'.
        self.expect("PUNCT", ";")

        # Create an Assignment AST node.
        return Assignment(
            name=name,
            value=value,
        )

    def parse_expression(self, min_precedence=0):
        """
        Parse a binary expression using precedence climbing.

        Grammar conceptually:
            expression := primary (operator expression)*

        The minimum precedence argument controls which
        operators are allowed to be consumed at this level.

        Example:
            x + y * 2

        Parsing process:

            1. Read x as the initial left expression.
            2. Encounter + (precedence 10).
            3. Parse the right side with minimum precedence 11.
            4. Encounter y, followed by * (precedence 20).
            5. Since 20 >= 11, multiplication is parsed first.
            6. Construct x + (y * 2).

        This produces the correct operator precedence
        without requiring a separate parser method for
        every precedence level.
        """

        # -------------------------------------------------
        # Start by parsing the leftmost primary expression.
        #
        # It may be an integer, variable or parenthesized
        # expression.
        # -------------------------------------------------
        left = self.parse_unary_expression()

        # -------------------------------------------------
        # Continue while the next token is a supported
        # binary operator with sufficient precedence.
        # -------------------------------------------------
        while True:

            token = self.current()

            # Only operator tokens can continue a binary
            # expression.
            if token.kind != "OP":
                break

            # Determine how strongly this operator binds.
            precedence = self.get_precedence(token.value)

            # If the operator has lower precedence than
            # the current parsing level, leave it for the
            # caller to process.
            if precedence < min_precedence:
                break

            # Consume the operator.
            operator = self.advance().value

            # -------------------------------------------------
            # Parse the right-hand side recursively.
            #
            # Adding 1 to the precedence makes operators
            # of equal precedence associate to the left.
            #
            # For example:
            #     10 - 5 - 2
            #
            # Becomes:
            #     (10 - 5) - 2
            # -------------------------------------------------
            right = self.parse_expression(precedence + 1)

            # -------------------------------------------------
            # Combine the left and right expressions into
            # a new BinaryExpression AST node.
            #
            # The resulting expression becomes the new
            # left side for the next iteration.
            # -------------------------------------------------
            left = BinaryExpression(
                left=left,
                operator=operator,
                right=right,
            )

        # Return the complete expression tree.
        return left

    def parse_unary_expression(self):
        token = self.current()
        if token.kind == "OP" and token.value == "!":
            self.advance()
            return UnaryExpression(
                operator="!",
                operand=self.parse_unary_expression(),
            )
        if token.kind == "OP" and token.value == "-":
            self.advance()
            return BinaryExpression(
                left=IntLiteral(value=0),
                operator="-",
                right=self.parse_unary_expression(),
            )
        if token.kind == "OP" and token.value in ("&", "*"):
            operator = self.advance().value
            operand = self.parse_unary_expression()
            if operator == "&":
                return AddressOf(operand=operand)
            return Dereference(operand=operand)

        return self.parse_postfix_expression()

    def parse_postfix_expression(self):
        expression = self.parse_primary()
        while (
            self.current().kind == "PUNCT"
            and self.current().value == "["
        ):
            self.advance()
            index = self.parse_expression()
            self.expect("PUNCT", "]")
            expression = ArraySubscript(base=expression, index=index)
        return expression

    def parse_array_assignment(self):
        target = self.parse_postfix_expression()
        if not isinstance(target, ArraySubscript):
            token = self.current()
            raise ParserError(
                f"{token.line}:{token.column}: expected array subscript"
            )

        self.expect("OP", "=")
        value = self.parse_expression()
        self.expect("PUNCT", ";")
        return ArrayAssignment(target=target, value=value)

    def parse_pointer_assignment(self):
        target = self.parse_unary_expression()
        if not isinstance(target, Dereference):
            token = self.current()
            raise ParserError(
                f"{token.line}:{token.column}: expected dereference assignment"
            )

        self.expect("OP", "=")
        value = self.parse_expression()
        self.expect("PUNCT", ";")
        return PointerAssignment(pointer=target.operand, value=value)

    def parse_while_statement(self):
        """
        Parse a while loop.

        Grammar:
            while_statement := "while" "(" expression ")" block

        Example:
            while (x < 10) {
                x = x + 1;
            }

        The condition is evaluated before every iteration.
        If it is false initially, the body is never executed.
        """

        # Consume the while keyword.
        self.expect("KEYWORD", "while")

        # Opening parenthesis.
        self.expect("PUNCT", "(")

        # Parse the loop condition.
        condition = self.parse_expression()

        # Closing parenthesis.
        self.expect("PUNCT", ")")

        # Parse the loop body.
        body = self.parse_block()

        # Construct the While AST node.
        return While(
            condition=condition,
            body=body,
        )

    def parse_do_while_statement(self):
        """
        Parse a do-while loop.

        Grammar:
            do_while_statement :=
                "do" block "while" "(" expression ")" ";"

        Example:
            do {
                x = x + 1;
            } while (x < 10);

        Unlike a normal while loop, the body executes
        before the condition is evaluated.

        Therefore, it always executes at least once.
        """

        # Consume the do keyword.
        self.expect("KEYWORD", "do")

        # Parse the loop body.
        body = self.parse_block()

        # The while keyword follows the closing brace.
        self.expect("KEYWORD", "while")

        # Opening parenthesis.
        self.expect("PUNCT", "(")

        # Parse the condition.
        condition = self.parse_expression()

        # Closing parenthesis.
        self.expect("PUNCT", ")")

        # A do-while statement ends with a semicolon.
        self.expect("PUNCT", ";")

        # Construct the DoWhile AST node.
        return DoWhile(
            body=body,
            condition=condition,
        )

