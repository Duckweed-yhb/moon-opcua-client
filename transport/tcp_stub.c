#if defined(_WIN32) && defined(_MSC_VER)
#pragma comment(lib, "ws2_32.lib")
#endif

#include "moonbit.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <arpa/inet.h>
#include <errno.h>
#include <netdb.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>
#endif

/* Default 10 s socket timeouts so a stalled peer cannot hang the client
 * indefinitely. Connect itself remains blocking; see DELIVERY notes. */
static void opcua_set_timeouts(int64_t fd) {
#ifdef _WIN32
    DWORD timeout_ms = 10000;
    setsockopt((SOCKET)fd, SOL_SOCKET, SO_RCVTIMEO, (const char *)&timeout_ms,
               sizeof(timeout_ms));
    setsockopt((SOCKET)fd, SOL_SOCKET, SO_SNDTIMEO, (const char *)&timeout_ms,
               sizeof(timeout_ms));
#else
    struct timeval tv;
    tv.tv_sec = 10;
    tv.tv_usec = 0;
    setsockopt((int)fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt((int)fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
#endif
}

static int32_t opcua_net_init(void) {
#ifdef _WIN32
  static int32_t initialized = -1;
  if (initialized < 0) {
    WSADATA data;
    initialized = WSAStartup(MAKEWORD(2, 2), &data) == 0 ? 1 : 0;
  }
  return initialized;
#else
  return 1;
#endif
}

int64_t opcua_tcp_connect(moonbit_string_t host, int32_t port) {
  if (opcua_net_init() != 1) return -1;
  int32_t length = (int32_t)Moonbit_array_length(host);
  char hostname[256];
  if (length == 0 || length >= (int32_t)sizeof(hostname) || port < 1 || port > 65535) return -1;
  for (int32_t i = 0; i < length; i++) {
    if (host[i] == 0 || host[i] > 127) return -1;
    hostname[i] = (char)host[i];
  }
  hostname[length] = 0;
  struct addrinfo hints, *addresses = NULL;
  memset(&hints, 0, sizeof(hints));
  hints.ai_family = AF_UNSPEC;
  hints.ai_socktype = SOCK_STREAM;
  hints.ai_protocol = IPPROTO_TCP;
  char service[6];
  snprintf(service, sizeof(service), "%d", port);
  if (getaddrinfo(hostname, service, &hints, &addresses) != 0) return -1;
  int64_t result = -1;
  for (struct addrinfo *ai = addresses; ai != NULL; ai = ai->ai_next) {
#ifdef _WIN32
    SOCKET socket_fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
    if (socket_fd == INVALID_SOCKET) continue;
#else
    int socket_fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
    if (socket_fd < 0) continue;
#endif
    if (connect(socket_fd, ai->ai_addr, (int)ai->ai_addrlen) == 0) {
      result = (int64_t)socket_fd;
      opcua_set_timeouts(result);
      break;
    }
#ifdef _WIN32
    closesocket(socket_fd);
#else
    close(socket_fd);
#endif
  }
  freeaddrinfo(addresses);
  return result;
}

int32_t opcua_tcp_write(int64_t fd, moonbit_string_t data) {
  int32_t length = (int32_t)Moonbit_array_length(data);
  if (length == 0) return 0;
  char *buffer = (char *)malloc((size_t)length);
  if (buffer == NULL) return -1;
  for (int32_t i = 0; i < length; i++) buffer[i] = (char)(data[i] & 0xFF);
  int32_t total = 0;
  while (total < length) {
#ifdef _WIN32
    int32_t sent = (int32_t)send((SOCKET)fd, buffer + total, length - total, 0);
#else
    int32_t sent = (int32_t)send((int)fd, buffer + total, (size_t)(length - total), 0);
#endif
    if (sent <= 0) { free(buffer); return sent < 0 ? -1 : total; }
    total += sent;
  }
  free(buffer);
  return total;
}

moonbit_string_t opcua_tcp_read(int64_t fd, int32_t max, int32_t *status) {
  if (max <= 0) { *status = -1; return moonbit_make_string(0, 0); }
  char *buffer = (char *)malloc((size_t)max);
  if (buffer == NULL) { *status = -2; return moonbit_make_string(0, 0); }
#ifdef _WIN32
  int32_t received = (int32_t)recv((SOCKET)fd, buffer, max, 0);
#else
  int32_t received = (int32_t)recv((int)fd, buffer, (size_t)max, 0);
#endif
  if (received <= 0) {
    if (received == 0) {
      *status = 0;
    } else {
#ifdef _WIN32
      int last_error = WSAGetLastError();
      *status = last_error == WSAETIMEDOUT ? -3 : -1;
#else
      *status = (errno == EAGAIN || errno == EWOULDBLOCK) ? -3 : -1;
#endif
    }
    free(buffer);
    return moonbit_make_string(0, 0);
  }
  *status = 1;
  moonbit_string_t output = moonbit_make_string(received, 0);
  for (int32_t i = 0; i < received; i++) output[i] = (uint16_t)(unsigned char)buffer[i];
  free(buffer);
  return output;
}

void opcua_tcp_close(int64_t fd) {
#ifdef _WIN32
  closesocket((SOCKET)fd);
#else
  close((int)fd);
#endif
}
