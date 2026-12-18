#include <stdio.h>

void write_char(char *destination, char value)
{
    *destination = value;
}

int main(void)
{
    char letter;
    char *letter_pointer;
    int code;

    letter = 'A';
    letter_pointer = &letter;
    write_char(letter_pointer, 'K');

    code = letter;
    printf("Character: %c, code: %d\n", letter, code);

    return code;
}
