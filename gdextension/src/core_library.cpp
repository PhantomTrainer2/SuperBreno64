#include "core_library.h"

#include <windows.h>

#include <cstring>

bool CoreLibrary::load(const std::wstring &p_path, std::string &r_error) {
	unload();

	// A second user would share, and corrupt, the state of the first one
	if (GetModuleHandleW(p_path.c_str()) != nullptr) {
		r_error = "o core ja esta em uso por outro SM64Runtime";
		return false;
	}
	HMODULE module = LoadLibraryW(p_path.c_str());
	if (module == nullptr) {
		r_error = "LoadLibraryW falhou (erro " + std::to_string(GetLastError()) + ")";
		return false;
	}
	handle = module;

#define SM64_LOAD(m_name)                                                      \
	{                                                                          \
		FARPROC proc = GetProcAddress(module, "sm64_bridge_" #m_name);         \
		if (proc == nullptr) {                                                 \
			r_error = "sm64_bridge_" #m_name " nao existe na DLL; recompile-a"; \
			unload();                                                          \
			return false;                                                      \
		}                                                                      \
		std::memcpy(&m_name, &proc, sizeof(proc));                             \
	}
	SM64_CORE_FUNCTIONS(SM64_LOAD)
#undef SM64_LOAD
	FARPROC proc = GetProcAddress(module, "sm64_rom_load");
	std::memcpy(&load_rom, &proc, sizeof(proc));
	proc = GetProcAddress(module, "sm64_rom_get_progress");
	std::memcpy(&get_rom_progress, &proc, sizeof(proc));
	proc = GetProcAddress(module, "sm64_rom_merge_progress");
	std::memcpy(&merge_rom_progress, &proc, sizeof(proc));

	if (get_api_version() != SM64_BRIDGE_API_VERSION) {
		r_error = "a DLL usa a API v" + std::to_string(get_api_version()) + ", mas a extensao espera a v" +
				std::to_string(SM64_BRIDGE_API_VERSION);
		unload();
		return false;
	}
	return true;
}

void CoreLibrary::unload() {
	if (handle == nullptr) {
		return;
	}
	if (shutdown != nullptr) {
		shutdown();
	}
#define SM64_CLEAR(m_name) m_name = nullptr;
	SM64_CORE_FUNCTIONS(SM64_CLEAR)
	load_rom = nullptr;
	get_rom_progress = nullptr;
	merge_rom_progress = nullptr;
#undef SM64_CLEAR
	FreeLibrary(static_cast<HMODULE>(handle));
	handle = nullptr;
}

static bool to_ansi(const std::wstring &p_text, std::string &r_text) {
	BOOL lossy = FALSE;
	const int size = WideCharToMultiByte(CP_ACP, WC_NO_BEST_FIT_CHARS, p_text.c_str(), -1, nullptr, 0, nullptr, &lossy);
	if (size <= 0 || lossy) {
		return false;
	}
	r_text.resize(size);
	WideCharToMultiByte(CP_ACP, WC_NO_BEST_FIT_CHARS, p_text.c_str(), -1, r_text.data(), size, nullptr, nullptr);
	r_text.resize(size - 1); // Terminator
	return true;
}

bool path_to_ansi(const std::wstring &p_directory, std::string &r_path) {
	if (to_ansi(p_directory, r_path)) {
		return true;
	}
	// The 8.3 name is always ASCII, when the volume has them enabled
	wchar_t short_path[MAX_PATH];
	const DWORD length = GetShortPathNameW(p_directory.c_str(), short_path, MAX_PATH);
	return length > 0 && length < MAX_PATH && to_ansi(short_path, r_path);
}
