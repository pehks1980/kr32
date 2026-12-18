#include <stdio.h>

void multiply_and_add(int *value)
{
    *value = (2 + 3) * (4 + 5) + *value;
}


int main(void)
{
    int result;
    result = 10;
    multiply_and_add(&result);

    printf("Result: %d\n", result); // Output: Result: 55

    return result;
}
