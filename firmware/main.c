#include <stdint.h>
#include <gpio_regs.h>
#include <uart_regs.h>

#define GPIO_LED_MASK 0x1FU

static void uart_send_char(uint8_t data)
{
    /* Wait until the UART transmitter is ready. */
    while ((UCSR->U_STAT & UCSR_U_STAT_READY_MASK) == 0U)
    {
        /* Wait for the previous character to finish. */
    }

    /* Load the character into the UART data register. */
    UCSR->U_DATA = data;

    /* Start transmission using a full-register write. */
    UCSR->U_CTRL = UCSR_U_CTRL_START_MASK;
}

static void uart_send_string(const char *message)
{
    while (*message != '\0')
    {
        uart_send_char((uint8_t)*message);
        message++;
    }
}

int main(void)
{
    static const char message[] = "RISC-V SoC ready!\r\n";

    /* Transmit the startup message once. */
    uart_send_string(message);

    /* Exercise all five GPIO outputs continuously. */
    uint32_t led_position = 0U;

    while (1)
    {
        GCSR->GPIO_0 = (1U << led_position) & GPIO_LED_MASK;

        led_position++;

        if (led_position >= 5U)
        {
            led_position = 0U;
        }
    }

    return 0;
}
