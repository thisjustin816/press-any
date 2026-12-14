#ifndef PRESS_ANY_TEST_BUTTON_STATUS_H
#define PRESS_ANY_TEST_BUTTON_STATUS_H

#define BUTTON_STATUS_WIDTH 14

static void format_button_status(uint8_t buttons, char output[BUTTON_STATUS_WIDTH + 1])
{
    static const struct {
        uint8_t mask;
        const char *label;
    } labels[] = {
        {J_UP, "UP "}, {J_DOWN, "DOWN "}, {J_LEFT, "LEFT "}, {J_RIGHT, "RIGHT "},
        {J_A, "A "}, {J_B, "B "}, {J_SELECT, "SEL "}, {J_START, "START "},
    };
    uint8_t length = 0;
    uint8_t i;

    for (i = 0; i < sizeof(labels) / sizeof(labels[0]) && length < BUTTON_STATUS_WIDTH; ++i) {
        if (buttons & labels[i].mask) {
            const char *label = labels[i].label;
            while (*label && length < BUTTON_STATUS_WIDTH) {
                output[length++] = *label++;
            }
        }
    }
    if (length == 0) output[length++] = '-';
    while (length < BUTTON_STATUS_WIDTH) output[length++] = ' ';
    output[length] = '\0';
}

#endif
