#pragma once

#include <stdbool.h>
#include <stdint.h>

struct winapp_packet {
	const void *local_addr;
	const void *remote_addr;
	uint16_t local_port;
	uint16_t remote_port;
	bool ipv6;
	bool tcp;
	int match;
};

#ifdef __CYGWIN__
bool winapp_load(const char *filename);
bool winapp_allowed(struct winapp_packet *packet);
#else
static inline bool winapp_allowed(struct winapp_packet *packet)
{
	(void)packet;
	return false;
}
#endif
