/*
 * cheryl-reboot: reboot with an argument string, e.g. "0 tryboot".
 *
 * BusyBox's reboot can't pass one. The Raspberry Pi kernel looks for
 * " tryboot" in it and asks the firmware to load tryboot.txt instead of
 * config.txt on the next boot only.
 *
 * Usage: cheryl-reboot [ARG]   (default "0 tryboot")
 */
#include <linux/reboot.h>
#include <stdio.h>
#include <sys/syscall.h>
#include <unistd.h>

int main(int argc, char **argv)
{
	const char *arg = argc > 1 ? argv[1] : "0 tryboot";

	sync();
	if (syscall(SYS_reboot, LINUX_REBOOT_MAGIC1, LINUX_REBOOT_MAGIC2,
		    LINUX_REBOOT_CMD_RESTART2, arg) < 0) {
		perror("reboot");
		return 1;
	}
	return 0;
}
