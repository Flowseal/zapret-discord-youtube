#ifdef __CYGWIN__

#include <winsock2.h>
#include <windows.h>
#include <iphlpapi.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#include "winapp.h"

#define APP_LIST_BYTES (1024 * 1024)

static wchar_t *app_paths;
static void *table_buffer;
static DWORD table_capacity;

bool winapp_load(const char *filename)
{
	FILE *file = fopen(filename, "rb");
	if (!file)
		return false;

	char *utf8 = malloc(APP_LIST_BYTES + 1);
	if (!utf8) {
		fclose(file);
		return false;
	}
	size_t length = fread(utf8, 1, APP_LIST_BYTES + 1, file);
	bool read_ok = !ferror(file) && length <= APP_LIST_BYTES;
	fclose(file);
	if (!read_ok) {
		free(utf8);
		return false;
	}
	utf8[length] = '\0';

	int chars = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8, -1, NULL, 0);
	wchar_t *paths = chars ? calloc((size_t)chars + 1, sizeof(*paths)) : NULL;
	if (!paths || !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8, -1, paths, chars)) {
		free(utf8);
		free(paths);
		return false;
	}
	free(utf8);
	for (wchar_t *p = paths; *p; ++p) {
		if (*p == L'\n' || *p == L'\r')
			*p = L'\0';
	}
	/* Keep empty lines out of the multi-string. */
	wchar_t *out = paths;
	for (wchar_t *p = paths; p < paths + chars - 1; ) {
		size_t len = wcslen(p);
		if (len) {
			memmove(out, p, (len + 1) * sizeof(*p));
			out += len + 1;
		}
		p += len + 1;
	}
	*out = L'\0';
	free(app_paths);
	app_paths = paths;
	return true;
}

static const void *socket_table(bool tcp, ULONG family)
{
	for (unsigned attempt = 0; attempt < 3; ++attempt) {
		DWORD size = table_capacity;
		DWORD result = tcp
			? GetExtendedTcpTable(table_buffer, &size, FALSE, family, TCP_TABLE_OWNER_PID_CONNECTIONS, 0)
			: GetExtendedUdpTable(table_buffer, &size, FALSE, family, UDP_TABLE_OWNER_PID, 0);
		if (result == NO_ERROR)
			return table_buffer;
		if (result != ERROR_INSUFFICIENT_BUFFER || size <= table_capacity)
			return NULL;
		void *buffer = realloc(table_buffer, size);
		if (!buffer)
			return NULL;
		table_buffer = buffer;
		table_capacity = size;
	}
	return NULL;
}

static bool same_owner(DWORD *owner, DWORD candidate)
{
	if (!candidate || (*owner && *owner != candidate))
		return false;
	*owner = candidate;
	return true;
}

static bool find_owner4(const struct winapp_packet *packet, DWORD *owner)
{
	DWORD local, remote;
	memcpy(&local, packet->local_addr, sizeof(local));
	memcpy(&remote, packet->remote_addr, sizeof(remote));
	if (packet->tcp) {
		const MIB_TCPTABLE_OWNER_PID *table = socket_table(true, AF_INET);
		if (!table)
			return false;
		for (DWORD i = 0; i < table->dwNumEntries; ++i) {
			const MIB_TCPROW_OWNER_PID *row = &table->table[i];
			if (row->dwState != MIB_TCP_STATE_TIME_WAIT && row->dwState != MIB_TCP_STATE_DELETE_TCB &&
			    row->dwLocalAddr == local && row->dwRemoteAddr == remote &&
			    (uint16_t)row->dwLocalPort == packet->local_port && (uint16_t)row->dwRemotePort == packet->remote_port &&
			    !same_owner(owner, row->dwOwningPid))
				return false;
		}
	} else {
		const MIB_UDPTABLE_OWNER_PID *table = socket_table(false, AF_INET);
		if (!table)
			return false;
		for (DWORD i = 0; i < table->dwNumEntries; ++i) {
			const MIB_UDPROW_OWNER_PID *row = &table->table[i];
			if ((!row->dwLocalAddr || row->dwLocalAddr == local) && (uint16_t)row->dwLocalPort == packet->local_port &&
			    !same_owner(owner, row->dwOwningPid))
				return false;
		}
	}
	return true;
}

static bool find_owner6(const struct winapp_packet *packet, DWORD *owner)
{
	const uint8_t any[16] = {0};
	uint8_t mapped_local[16] = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff};
	uint8_t mapped_remote[16];
	const void *local = packet->local_addr;
	const void *remote = packet->remote_addr;
	if (!packet->ipv6) {
		memcpy(mapped_remote, mapped_local, sizeof(mapped_remote));
		memcpy(mapped_local + 12, local, 4);
		memcpy(mapped_remote + 12, remote, 4);
		local = mapped_local;
		remote = mapped_remote;
	}
	if (packet->tcp) {
		const MIB_TCP6TABLE_OWNER_PID *table = socket_table(true, AF_INET6);
		if (!table)
			return false;
		for (DWORD i = 0; i < table->dwNumEntries; ++i) {
			const MIB_TCP6ROW_OWNER_PID *row = &table->table[i];
			if (row->dwState != MIB_TCP_STATE_TIME_WAIT && row->dwState != MIB_TCP_STATE_DELETE_TCB &&
			    !memcmp(row->ucLocalAddr, local, 16) && !memcmp(row->ucRemoteAddr, remote, 16) &&
			    (uint16_t)row->dwLocalPort == packet->local_port && (uint16_t)row->dwRemotePort == packet->remote_port &&
			    !same_owner(owner, row->dwOwningPid))
				return false;
		}
	} else {
		const MIB_UDP6TABLE_OWNER_PID *table = socket_table(false, AF_INET6);
		if (!table)
			return false;
		for (DWORD i = 0; i < table->dwNumEntries; ++i) {
			const MIB_UDP6ROW_OWNER_PID *row = &table->table[i];
			if ((!memcmp(row->ucLocalAddr, local, 16) || !memcmp(row->ucLocalAddr, any, 16)) &&
			    (uint16_t)row->dwLocalPort == packet->local_port && !same_owner(owner, row->dwOwningPid))
				return false;
		}
	}
	return true;
}

static bool match_path(DWORD pid, const FILETIME *started)
{
	HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
	if (!process)
		return false;
	wchar_t path[32768];
	DWORD length = sizeof(path) / sizeof(*path);
	FILETIME creation, exit, kernel, user;
	bool found = GetProcessTimes(process, &creation, &exit, &kernel, &user) &&
		CompareFileTime(&creation, started) < 1 && QueryFullProcessImageNameW(process, 0, path, &length);
	CloseHandle(process);
	if (!found)
		return false;
	for (const wchar_t *candidate = app_paths; *candidate; candidate += wcslen(candidate) + 1) {
		if (CompareStringOrdinal(candidate, -1, path, -1, TRUE) == CSTR_EQUAL)
			return true;
	}
	return false;
}

bool winapp_allowed(struct winapp_packet *packet)
{
	if (!packet || !app_paths || !*app_paths || !packet->local_addr)
		return false;
	if (packet->match)
		return packet->match > 0;

	FILETIME started;
	GetSystemTimeAsFileTime(&started);
	DWORD owner = 0;
	bool found = (packet->ipv6 || find_owner4(packet, &owner)) && find_owner6(packet, &owner) && owner;
	packet->match = found && match_path(owner, &started) ? 1 : -1;
	return packet->match > 0;
}

#endif
