#include "stdafx.h"

#include <PipeChannel.h>

using namespace weasel;
using namespace std;
using namespace boost;

#define _ThrowLastError throw ::GetLastError()
#define _ThrowCode(__c) throw __c
#define _ThrowIfNot(__c)                 \
  {                                      \
    DWORD err;                           \
    if ((err = ::GetLastError()) != __c) \
      throw err;                         \
  }

// Hard upper bound for any single client-side IPC I/O operation (ms).
// Guarantees explorer.exe and host UI threads never hang if server stalls.
static constexpr DWORD kClientPipeIoTimeoutMs = 250;
static constexpr DWORD kClientPipeConnectWaitMs = 60;
static constexpr int kClientPipeConnectMaxAttempts = 2;

PipeChannelBase::PipeChannelBase(std::wstring&& pn_cmd,
                                 size_t bs = 4 * 1024,
                                 SECURITY_ATTRIBUTES* s = NULL)
    : pname(pn_cmd),
      write_stream(nullptr),
      buff_size(bs),
      buffer(std::make_unique<char[]>(bs)),
      hpipe(INVALID_HANDLE_VALUE),
      hIoEvent(NULL),
      is_overlapped(false),
      has_body(false),
      sa(s) {}

PipeChannelBase::PipeChannelBase(PipeChannelBase&& r)
    : write_stream(std::move(r.write_stream)),
      pname(std::move(r.pname)),
      buff_size(r.buff_size),
      buffer(std::move(r.buffer)),
      hpipe(r.hpipe),
      hIoEvent(r.hIoEvent),
      is_overlapped(r.is_overlapped),
      has_body(r.has_body),
      sa(r.sa) {
  r.hpipe = INVALID_HANDLE_VALUE;
  r.hIoEvent = NULL;
  r.is_overlapped = false;
}

PipeChannelBase::~PipeChannelBase() {
  _FinalizePipe(hpipe);
  if (hIoEvent != NULL) {
    ::CloseHandle(hIoEvent);
    hIoEvent = NULL;
  }
}

HANDLE PipeChannelBase::_EnsureIoEvent() {
  if (hIoEvent == NULL) {
    hIoEvent = ::CreateEventW(NULL, TRUE, FALSE, NULL);
  } else {
    ::ResetEvent(hIoEvent);
  }
  return hIoEvent;
}

bool PipeChannelBase::_Ensure() {
  try {
    if (_Invalid(hpipe)) {
      hpipe = _Connect(pname.c_str());
      return !_Invalid(hpipe);
    }
  } catch (...) {
    return false;
  }

  return true;
}

HANDLE PipeChannelBase::_Connect(const wchar_t* name) {
  HANDLE pipe = INVALID_HANDLE_VALUE;
  for (int attempt = 0; attempt < kClientPipeConnectMaxAttempts; ++attempt) {
    pipe = _TryConnect();
    if (!_Invalid(pipe))
      break;
    if (!::WaitNamedPipe(name, kClientPipeConnectWaitMs)) {
      _ThrowLastError;
    }
  }
  if (_Invalid(pipe)) {
    _ThrowCode((DWORD)ERROR_TIMEOUT);
  }
  DWORD mode = PIPE_READMODE_MESSAGE;
  if (!SetNamedPipeHandleState(pipe, &mode, NULL, NULL)) {
    DWORD err = ::GetLastError();
    ::CloseHandle(pipe);
    throw err;
  }
  is_overlapped = true;
  return pipe;
}

void PipeChannelBase::_Reconnect() {
  _FinalizePipe(hpipe);
  _Ensure();
}

HANDLE PipeChannelBase::_TryConnect() {
  // Open client pipe with FILE_FLAG_OVERLAPPED so ReadFile/WriteFile support
  // strict timeouts and can never deadlock explorer.exe or target apps.
  auto pipe = ::CreateFile(pname.c_str(), GENERIC_READ | GENERIC_WRITE, 0, NULL,
                           OPEN_EXISTING, FILE_FLAG_OVERLAPPED, NULL);
  if (!_Invalid(pipe)) {
    return pipe;
  }
  // being busy is not really an error since we just need to wait briefly.
  _ThrowIfNot(ERROR_PIPE_BUSY);
  return INVALID_HANDLE_VALUE;
}

size_t PipeChannelBase::_WritePipe(HANDLE pipe, size_t s, char* b) {
  if (_Invalid(pipe)) {
    _ThrowCode((DWORD)ERROR_INVALID_HANDLE);
  }
  DWORD lwritten = 0;
  if (is_overlapped) {
    HANDLE ev = _EnsureIoEvent();
    if (!ev) {
      _ThrowLastError;
    }
    OVERLAPPED ov = {};
    ov.hEvent = ev;
    BOOL ok = ::WriteFile(pipe, b, static_cast<DWORD>(s), &lwritten, &ov);
    if (!ok) {
      DWORD err = ::GetLastError();
      if (err == ERROR_IO_PENDING) {
        DWORD wait = ::WaitForSingleObject(ev, kClientPipeIoTimeoutMs);
        if (wait != WAIT_OBJECT_0) {
          ::CancelIoEx(pipe, &ov);
          ::GetOverlappedResult(pipe, &ov, &lwritten, TRUE);
          if (pipe == hpipe)
            _FinalizePipe(hpipe);
          _ThrowCode((DWORD)ERROR_TIMEOUT);
        }
        if (!::GetOverlappedResult(pipe, &ov, &lwritten, FALSE) ||
            lwritten == 0) {
          DWORD ovErr = ::GetLastError();
          if (pipe == hpipe)
            _FinalizePipe(hpipe);
          throw ovErr;
        }
      } else {
        if (pipe == hpipe)
          _FinalizePipe(hpipe);
        throw err;
      }
    }
    if (lwritten == 0) {
      _ThrowCode((DWORD)ERROR_WRITE_FAULT);
    }
    return lwritten;
  }

  if (!::WriteFile(pipe, b, static_cast<DWORD>(s), &lwritten, NULL) ||
      lwritten <= 0) {
    _ThrowLastError;
  }
  ::FlushFileBuffers(pipe);
  return lwritten;
}

void PipeChannelBase::_FinalizePipe(HANDLE& p) {
  if (!_Invalid(p)) {
    if (!is_overlapped) {
      DisconnectNamedPipe(p);
    }
    CloseHandle(p);
  }
  p = INVALID_HANDLE_VALUE;
}

bool PipeChannelBase::_ReadPipeChunk(HANDLE pipe,
                                     LPVOID dst,
                                     DWORD len,
                                     DWORD& lread,
                                     DWORD& err) {
  lread = 0;
  err = ERROR_SUCCESS;
  if (is_overlapped) {
    HANDLE ev = _EnsureIoEvent();
    if (!ev) {
      err = ::GetLastError();
      return false;
    }
    OVERLAPPED ov = {};
    ov.hEvent = ev;
    BOOL ok = ::ReadFile(pipe, dst, len, &lread, &ov);
    if (ok) {
      return true;
    }
    err = ::GetLastError();
    if (err == ERROR_IO_PENDING) {
      DWORD wait = ::WaitForSingleObject(ev, kClientPipeIoTimeoutMs);
      if (wait != WAIT_OBJECT_0) {
        ::CancelIoEx(pipe, &ov);
        ::GetOverlappedResult(pipe, &ov, &lread, TRUE);
        if (pipe == hpipe)
          _FinalizePipe(hpipe);
        err = ERROR_TIMEOUT;
        return false;
      }
      if (::GetOverlappedResult(pipe, &ov, &lread, FALSE)) {
        err = ERROR_SUCCESS;
        return true;
      }
      err = ::GetLastError();
      if (err != ERROR_MORE_DATA && pipe == hpipe) {
        _FinalizePipe(hpipe);
      }
      return false;
    }
    if (err != ERROR_MORE_DATA && pipe == hpipe) {
      _FinalizePipe(hpipe);
    }
    return false;
  }

  BOOL ok = ::ReadFile(pipe, dst, len, &lread, NULL);
  if (!ok) {
    err = ::GetLastError();
    return false;
  }
  return true;
}

void PipeChannelBase::_Receive(HANDLE pipe, LPVOID msg, size_t rec_len) {
  if (_Invalid(pipe)) {
    _ThrowCode((DWORD)ERROR_INVALID_HANDLE);
  }
  DWORD lread = 0;
  DWORD err = ERROR_SUCCESS;
  if (!_ReadPipeChunk(pipe, msg, static_cast<DWORD>(rec_len), lread, err)) {
    if (err != ERROR_MORE_DATA) {
      throw err;
    }
    memset(buffer.get(), 0, buff_size);
    if (!_ReadPipeChunk(pipe, buffer.get(), static_cast<DWORD>(buff_size),
                        lread, err)) {
      throw err;
    }
  }
  has_body = false;
}

HANDLE PipeChannelBase::_ConnectServerPipe(std::wstring& pn) {
  HANDLE pipe =
      CreateNamedPipe(pn.c_str(), PIPE_ACCESS_DUPLEX,
                      PIPE_TYPE_MESSAGE | PIPE_READMODE_MESSAGE | PIPE_WAIT,
                      PIPE_UNLIMITED_INSTANCES, static_cast<DWORD>(buff_size),
                      static_cast<DWORD>(buff_size), 0, sa);
  if (pipe == INVALID_HANDLE_VALUE || !::ConnectNamedPipe(pipe, NULL)) {
    _ThrowLastError;
  }
  return pipe;
}
