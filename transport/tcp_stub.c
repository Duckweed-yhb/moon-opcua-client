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
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <poll.h>
#include <sys/socket.h>
#include <time.h>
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

/* Non-blocking connect with a deadline. status: 0 connected, -1 generic
 * failure, -3 connect timeout. A non-positive timeout_ms keeps the legacy
 * blocking behavior. */
int64_t opcua_tcp_connect_timeout(moonbit_string_t host, int32_t port,
                                  int32_t timeout_ms, int32_t *status) {
  *status = -1;
  if (opcua_net_init() != 1) return -1;
  int32_t length = (int32_t)Moonbit_array_length(host);
  char hostname[256];
  if (length == 0 || length >= (int32_t)sizeof(hostname) || port < 1 ||
      port > 65535) {
    *status = -1;
    return -1;
  }
  for (int32_t i = 0; i < length; i++) {
    if (host[i] == 0 || host[i] > 127) {
      *status = -1;
      return -1;
    }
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
  if (getaddrinfo(hostname, service, &hints, &addresses) != 0) {
    *status = -1;
    return -1;
  }
  int64_t result = -1;
  int32_t timed_out = 0;
  for (struct addrinfo *ai = addresses; ai != NULL; ai = ai->ai_next) {
#ifdef _WIN32
    SOCKET socket_fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
    if (socket_fd == INVALID_SOCKET) continue;
    u_long nb = 1;
    ioctlsocket(socket_fd, FIONBIO, &nb);
#else
    int socket_fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
    if (socket_fd < 0) continue;
    int flags = fcntl(socket_fd, F_GETFL, 0);
    fcntl(socket_fd, F_SETFL, flags | O_NONBLOCK);
#endif
    int connected = 0;
    if (connect(socket_fd, ai->ai_addr, (int)ai->ai_addrlen) == 0) {
      connected = 1;
    } else {
#ifdef _WIN32
      int last_error = WSAGetLastError();
      if (last_error != WSAEWOULDBLOCK) {
        closesocket(socket_fd);
        continue;
      }
      fd_set write_set, except_set;
      FD_ZERO(&write_set);
      FD_ZERO(&except_set);
      FD_SET(socket_fd, &write_set);
      FD_SET(socket_fd, &except_set);
      struct timeval tv;
      tv.tv_sec = timeout_ms / 1000;
      tv.tv_usec = (timeout_ms % 1000) * 1000;
      int sel = select(0, NULL, &write_set, &except_set, &tv);
      if (sel == 0) {
        timed_out = 1;
        closesocket(socket_fd);
        continue;
      }
      if (sel < 0 || FD_ISSET(socket_fd, &except_set)) {
        closesocket(socket_fd);
        continue;
      }
      int so_error = 0;
      int so_len = (int)sizeof(so_error);
      getsockopt(socket_fd, SOL_SOCKET, SO_ERROR, (char *)&so_error, &so_len);
      if (so_error != 0) {
        closesocket(socket_fd);
        continue;
      }
#else
      if (errno != EINPROGRESS) {
        close(socket_fd);
        continue;
      }
      struct pollfd poll_fd;
      poll_fd.fd = socket_fd;
      poll_fd.events = POLLOUT;
      int pr = poll(&poll_fd, 1, timeout_ms);
      if (pr == 0) {
        timed_out = 1;
        close(socket_fd);
        continue;
      }
      if (pr < 0 || !(poll_fd.revents & POLLOUT)) {
        close(socket_fd);
        continue;
      }
      int so_error = 0;
      socklen_t so_len = (socklen_t)sizeof(so_error);
      getsockopt(socket_fd, SOL_SOCKET, SO_ERROR, &so_error, &so_len);
      if (so_error != 0) {
        close(socket_fd);
        continue;
      }
#endif
      connected = 1;
    }
    if (connected) {
#ifdef _WIN32
      u_long nb0 = 0;
      ioctlsocket(socket_fd, FIONBIO, &nb0);
#else
      fcntl(socket_fd, F_SETFL, flags);
#endif
      result = (int64_t)socket_fd;
      opcua_set_timeouts(result);
      break;
    }
  }
  freeaddrinfo(addresses);
  *status = timed_out ? -3 : (result < 0 ? -1 : 0);
  return result;
}

int64_t opcua_tcp_now_ms(void) {
#ifdef _WIN32
  /* Monotonic since boot; matches CLOCK_MONOTONIC below so deadlines and
     KeepAlive deltas mean the same thing on every host. */
  return (int64_t)GetTickCount64();
#else
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
#endif
}

int64_t opcua_tcp_wall_ms(void) {
#ifdef _WIN32
  FILETIME ft;
  GetSystemTimeAsFileTime(&ft);
  ULARGE_INTEGER u;
  u.LowPart = ft.dwLowDateTime;
  u.HighPart = ft.dwHighDateTime;
  /* FILETIME is 100ns ticks since 1601-01-01; shift to the Unix epoch. */
  return (int64_t)(u.QuadPart / 10000) - 11644473600000LL;
#else
  struct timespec ts;
  clock_gettime(CLOCK_REALTIME, &ts);
  return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
#endif
}

void opcua_tcp_sleep(int32_t milliseconds) {
  if (milliseconds <= 0) return;
#ifdef _WIN32
  Sleep((DWORD)milliseconds);
#else
  struct timespec ts;
  ts.tv_sec = milliseconds / 1000;
  ts.tv_nsec = (milliseconds % 1000) * 1000000L;
  nanosleep(&ts, NULL);
#endif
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

/* ------------------------------------------------------------------------- *
 * Test-only loopback helpers.
 *
 * transport_wbtest.mbt needs a real listening socket so the socket-level
 * failure paths (receive timeout, peer close, half-frame truncation) are
 * exercised against the operating system rather than a scripting harness.
 * Nothing in the client library calls these.
 * ------------------------------------------------------------------------- */

/* Bind and listen on 127.0.0.1 with an ephemeral port; the chosen port is
 * written back through port_io. Returns the listener fd, or -1. */
int64_t opcua_test_listen(int32_t *port_io) {
  if (opcua_net_init() != 1) return -1;
#ifdef _WIN32
  SOCKET listener = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (listener == INVALID_SOCKET) return -1;
  struct sockaddr_in address;
  memset(&address, 0, sizeof(address));
  address.sin_family = AF_INET;
  address.sin_port = 0;
  address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (bind(listener, (struct sockaddr *)&address, (int)sizeof(address)) != 0) {
    closesocket(listener);
    return -1;
  }
  if (listen(listener, 4) != 0) {
    closesocket(listener);
    return -1;
  }
  int length = (int)sizeof(address);
  if (getsockname(listener, (struct sockaddr *)&address, &length) != 0) {
    closesocket(listener);
    return -1;
  }
  *port_io = (int32_t)ntohs(address.sin_port);
  return (int64_t)listener;
#else
  int listener = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (listener < 0) return -1;
  struct sockaddr_in address;
  memset(&address, 0, sizeof(address));
  address.sin_family = AF_INET;
  address.sin_port = 0;
  address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (bind(listener, (struct sockaddr *)&address, sizeof(address)) != 0) {
    close(listener);
    return -1;
  }
  if (listen(listener, 4) != 0) {
    close(listener);
    return -1;
  }
  socklen_t length = (socklen_t)sizeof(address);
  if (getsockname(listener, (struct sockaddr *)&address, &length) != 0) {
    close(listener);
    return -1;
  }
  *port_io = (int32_t)ntohs(address.sin_port);
  return (int64_t)listener;
#endif
}

/* Accept one pending loopback connection, waiting at most timeout_ms. Returns
 * the connection fd, or -1. */
int64_t opcua_test_accept(int64_t listener_fd, int32_t timeout_ms) {
#ifdef _WIN32
  fd_set read_set;
  FD_ZERO(&read_set);
  FD_SET((SOCKET)listener_fd, &read_set);
  struct timeval tv;
  tv.tv_sec = timeout_ms / 1000;
  tv.tv_usec = (timeout_ms % 1000) * 1000;
  if (select(0, &read_set, NULL, NULL, &tv) <= 0) return -1;
  SOCKET connection = accept((SOCKET)listener_fd, NULL, NULL);
  if (connection == INVALID_SOCKET) return -1;
  return (int64_t)connection;
#else
  struct pollfd poll_fd;
  poll_fd.fd = (int)listener_fd;
  poll_fd.events = POLLIN;
  poll_fd.revents = 0;
  if (poll(&poll_fd, 1, timeout_ms) <= 0) return -1;
  int connection = accept((int)listener_fd, NULL, NULL);
  if (connection < 0) return -1;
  return (int64_t)connection;
#endif
}

/* Apply a per-socket receive timeout in milliseconds. A non-positive value
 * restores the default 10 s wait. Returns 0 on success, -1 on failure. */
int32_t opcua_tcp_set_recv_timeout(int64_t fd, int32_t timeout_ms) {
  int32_t ms = timeout_ms <= 0 ? 10000 : timeout_ms;
#ifdef _WIN32
  DWORD timeout = (DWORD)ms;
  return setsockopt((SOCKET)fd, SOL_SOCKET, SO_RCVTIMEO,
                    (const char *)&timeout, sizeof(timeout)) == 0
             ? 0
             : -1;
#else
  struct timeval tv;
  tv.tv_sec = ms / 1000;
  tv.tv_usec = (ms % 1000) * 1000;
  return setsockopt((int)fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv)) == 0
             ? 0
             : -1;
#endif
}
