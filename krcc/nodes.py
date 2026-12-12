# for compatibility with Python 3.7, which does not support postponed evaluation of annotations
# used in class VariableDeclaration
from __future__ import annotations

from dataclasses import dataclass

# Represents an integer constant in the source, such as 42.
@dataclass
class IntLiteral:
    value: int


@dataclass
class CharLiteral:
    value: int


@dataclass
class BoolLiteral:
    value: int


@dataclass
class StringLiteral:
    value: str


# pritnf has arguments
@dataclass
class Print:
    format_string: StringLiteral
    arguments: list


# Represents a return statement, such as:
#     return 42;
#
# For now, its value is restricted to an integer literal.
# Later, it can hold expressions such as "return a + b;".
@dataclass
class Return:
    value: object


# Represents one function definition, for example:
#     int main(void) { return 42; }
@dataclass
class Function:
    return_type: str   # Function return type
    name: str          # Function name, e.g. "main"
    parameters: list   # Empty for the initial main(void) grammar
    body: list         # Statements inside the function
    is_prototype: bool = False


# Represents a complete C source file.
# A translation unit may eventually contain multiple functions
# and global declarations; initially, it contains one function.
@dataclass
class TranslationUnit:
    functions: list

@dataclass
class VariableDeclaration:
    var_type: str
    names: list
    pointer_declarators: list[int] | None = None
    array_sizes: list[int | None] | None = None
    initializers: list | None = None


@dataclass
class Variable:
    name: str


@dataclass
class AddressOf:
    operand: object


@dataclass
class Dereference:
    operand: object


@dataclass
class UnaryExpression:
    operator: str
    operand: object


@dataclass
class ArraySubscript:
    base: object
    index: object


@dataclass
class BinaryExpression:
    left: object
    operator: str
    right: object


@dataclass
class Assignment:
    name: str
    value: object


@dataclass
class PointerAssignment:
    pointer: object
    value: object


@dataclass
class ArrayAssignment:
    target: ArraySubscript
    value: object


@dataclass
class IfStatement:
    condition: object
    then_body: list
    else_body: list | None = None


@dataclass
class While:
    condition: object
    body: list


@dataclass
class DoWhile:
    body: list
    condition: object

# Represents one function parameter.
# Example: int a
@dataclass
class Parameter:
    var_type: str
    name: str

@dataclass
class CallExpression:
    name: str
    arguments: list


@dataclass
class CallStatement:
    expression: CallExpression
