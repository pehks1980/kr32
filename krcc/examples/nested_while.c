#include <stdio.h>

int main(void) {
    int x;
    int y;

    x = 0;
    y = 0;

    while (x < 3) {
        y = 0;

        while (y < 2) {
            y = y + 1;
        }

        x = x + 1;
    }
    printf("exit: %d", x + y);
    return x + y;
}
