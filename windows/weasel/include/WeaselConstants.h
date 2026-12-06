#pragma once

#define WEASEL_CODE_NAME "TriFecta"
#define WEASEL_REG_KEY L"Software\\TriFecta"
#define RIME_REG_KEY L"Software\\TriFecta"

#define STRINGIZE(x) #x
#define VERSION_STR(x) STRINGIZE(x)
#define WEASEL_VERSION VERSION_STR(VERSION_MAJOR.VERSION_MINOR.VERSION_PATCH)
