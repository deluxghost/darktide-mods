local ffi = Mods.lua.ffi

local filesystem = {}

local CREATE_ALWAYS = 2
local ERROR_ALREADY_EXISTS = 183
local ERROR_FILE_NOT_FOUND = 2
local ERROR_NO_MORE_FILES = 18
local ERROR_PATH_NOT_FOUND = 3
local FILE_ATTRIBUTE_DIRECTORY = 0x10
local FILE_ATTRIBUTE_NORMAL = 0x80
local FILE_SHARE_READ = 0x1
local GENERIC_READ = 0x80000000
local GENERIC_WRITE = 0x40000000
local INVALID_FILE_ATTRIBUTES = 0xFFFFFFFF
local MAX_DWORD_IO_SIZE = 0xFFFFFFFF
local MOVEFILE_REPLACE_EXISTING = 0x1
local MOVEFILE_WRITE_THROUGH = 0x8
local OPEN_EXISTING = 3
local CP_UTF8 = 65001

if not pcall(ffi.typeof, "CrosshairGenius_FILESYSTEM_CDEF") then
	ffi.cdef([[
		typedef struct { int unused; } CrosshairGenius_FILESYSTEM_CDEF;
		typedef void* CrosshairGenius_HANDLE;
		typedef unsigned long CrosshairGenius_DWORD;
		typedef int CrosshairGenius_BOOL;
		typedef unsigned short CrosshairGenius_WORD;
		typedef unsigned short CrosshairGenius_WCHAR;
		typedef struct {
			CrosshairGenius_DWORD dwLowDateTime;
			CrosshairGenius_DWORD dwHighDateTime;
		} CrosshairGenius_FILETIME;
		typedef struct {
			CrosshairGenius_DWORD dwFileAttributes;
			CrosshairGenius_FILETIME ftCreationTime;
			CrosshairGenius_FILETIME ftLastAccessTime;
			CrosshairGenius_FILETIME ftLastWriteTime;
			CrosshairGenius_DWORD nFileSizeHigh;
			CrosshairGenius_DWORD nFileSizeLow;
			CrosshairGenius_DWORD dwReserved0;
			CrosshairGenius_DWORD dwReserved1;
			CrosshairGenius_WCHAR cFileName[260];
			CrosshairGenius_WCHAR cAlternateFileName[14];
			CrosshairGenius_DWORD dwFileType;
			CrosshairGenius_DWORD dwCreatorType;
			CrosshairGenius_WORD wFinderFlags;
		} CrosshairGenius_WIN32_FIND_DATAW;

		typedef CrosshairGenius_HANDLE (*CrosshairGenius_CreateFileWFn)(
			const CrosshairGenius_WCHAR* lpFileName,
			CrosshairGenius_DWORD dwDesiredAccess,
			CrosshairGenius_DWORD dwShareMode,
			void* lpSecurityAttributes,
			CrosshairGenius_DWORD dwCreationDisposition,
			CrosshairGenius_DWORD dwFlagsAndAttributes,
			CrosshairGenius_HANDLE hTemplateFile
		);
		typedef CrosshairGenius_BOOL (*CrosshairGenius_ReadFileFn)(
			CrosshairGenius_HANDLE hFile,
			void* lpBuffer,
			CrosshairGenius_DWORD nNumberOfBytesToRead,
			CrosshairGenius_DWORD* lpNumberOfBytesRead,
			void* lpOverlapped
		);
		typedef CrosshairGenius_BOOL (*CrosshairGenius_WriteFileFn)(
			CrosshairGenius_HANDLE hFile,
			const void* lpBuffer,
			CrosshairGenius_DWORD nNumberOfBytesToWrite,
			CrosshairGenius_DWORD* lpNumberOfBytesWritten,
			void* lpOverlapped
		);
		typedef CrosshairGenius_BOOL (*CrosshairGenius_GetFileSizeExFn)(CrosshairGenius_HANDLE hFile, long long* lpFileSize);
		typedef CrosshairGenius_BOOL (*CrosshairGenius_CloseHandleFn)(CrosshairGenius_HANDLE hObject);
		typedef CrosshairGenius_BOOL (*CrosshairGenius_CreateDirectoryWFn)(const CrosshairGenius_WCHAR* lpPathName, void* lpSecurityAttributes);
		typedef CrosshairGenius_DWORD (*CrosshairGenius_GetFileAttributesWFn)(const CrosshairGenius_WCHAR* lpFileName);
		typedef CrosshairGenius_DWORD (*CrosshairGenius_GetEnvironmentVariableWFn)(
			const CrosshairGenius_WCHAR* lpName,
			CrosshairGenius_WCHAR* lpBuffer,
			CrosshairGenius_DWORD nSize
		);
		typedef CrosshairGenius_DWORD (*CrosshairGenius_GetLastErrorFn)(void);
		typedef CrosshairGenius_HANDLE (*CrosshairGenius_FindFirstFileWFn)(
			const CrosshairGenius_WCHAR* lpFileName,
			CrosshairGenius_WIN32_FIND_DATAW* lpFindFileData
		);
		typedef CrosshairGenius_BOOL (*CrosshairGenius_FindNextFileWFn)(
			CrosshairGenius_HANDLE hFindFile,
			CrosshairGenius_WIN32_FIND_DATAW* lpFindFileData
		);
		typedef CrosshairGenius_BOOL (*CrosshairGenius_FindCloseFn)(CrosshairGenius_HANDLE hFindFile);
		typedef CrosshairGenius_BOOL (*CrosshairGenius_MoveFileExWFn)(
			const CrosshairGenius_WCHAR* lpExistingFileName,
			const CrosshairGenius_WCHAR* lpNewFileName,
			CrosshairGenius_DWORD dwFlags
		);
		typedef CrosshairGenius_BOOL (*CrosshairGenius_DeleteFileWFn)(const CrosshairGenius_WCHAR* lpFileName);
		typedef int (*CrosshairGenius_MultiByteToWideCharFn)(
			unsigned int CodePage,
			unsigned long dwFlags,
			const char* lpMultiByteStr,
			int cbMultiByte,
			CrosshairGenius_WCHAR* lpWideCharStr,
			int cchWideChar
		);
		typedef int (*CrosshairGenius_WideCharToMultiByteFn)(
			unsigned int CodePage,
			unsigned long dwFlags,
			const CrosshairGenius_WCHAR* lpWideCharStr,
			int cchWideChar,
			char* lpMultiByteStr,
			int cbMultiByte,
			const char* lpDefaultChar,
			CrosshairGenius_BOOL* lpUsedDefaultChar
		);
	]])
end

local kernel32 = ffi.load("kernel32")

if not pcall(function ()
	return kernel32.GetModuleHandleA
end) then
	ffi.cdef("void* GetModuleHandleA(const char* lpModuleName);")
end
if not pcall(function ()
	return kernel32.GetProcAddress
end) then
	ffi.cdef("void* GetProcAddress(void* hModule, const char* lpProcName);")
end

local kernel32_module = kernel32.GetModuleHandleA("kernel32.dll")

if kernel32_module == nil then
	error("Failed to get the kernel32 module handle")
end

local function resolve_proc(name)
	local ok, address = pcall(kernel32.GetProcAddress, kernel32_module, name)

	if not ok then
		address = kernel32.GetProcAddress(ffi.cast("void*", kernel32_module), name)
	end
	if address == nil then
		error(string.format("Failed to resolve kernel32 function `%s`", name))
	end

	return address
end

local api = {
	close_handle = ffi.cast("CrosshairGenius_CloseHandleFn", resolve_proc("CloseHandle")),
	create_directory_w = ffi.cast("CrosshairGenius_CreateDirectoryWFn", resolve_proc("CreateDirectoryW")),
	create_file_w = ffi.cast("CrosshairGenius_CreateFileWFn", resolve_proc("CreateFileW")),
	delete_file_w = ffi.cast("CrosshairGenius_DeleteFileWFn", resolve_proc("DeleteFileW")),
	find_close = ffi.cast("CrosshairGenius_FindCloseFn", resolve_proc("FindClose")),
	find_first_file_w = ffi.cast("CrosshairGenius_FindFirstFileWFn", resolve_proc("FindFirstFileW")),
	find_next_file_w = ffi.cast("CrosshairGenius_FindNextFileWFn", resolve_proc("FindNextFileW")),
	get_environment_variable_w = ffi.cast("CrosshairGenius_GetEnvironmentVariableWFn", resolve_proc("GetEnvironmentVariableW")),
	get_file_attributes_w = ffi.cast("CrosshairGenius_GetFileAttributesWFn", resolve_proc("GetFileAttributesW")),
	get_file_size_ex = ffi.cast("CrosshairGenius_GetFileSizeExFn", resolve_proc("GetFileSizeEx")),
	get_last_error = ffi.cast("CrosshairGenius_GetLastErrorFn", resolve_proc("GetLastError")),
	multi_byte_to_wide_char = ffi.cast("CrosshairGenius_MultiByteToWideCharFn", resolve_proc("MultiByteToWideChar")),
	move_file_ex_w = ffi.cast("CrosshairGenius_MoveFileExWFn", resolve_proc("MoveFileExW")),
	read_file = ffi.cast("CrosshairGenius_ReadFileFn", resolve_proc("ReadFile")),
	wide_char_to_multi_byte = ffi.cast("CrosshairGenius_WideCharToMultiByteFn", resolve_proc("WideCharToMultiByte")),
	write_file = ffi.cast("CrosshairGenius_WriteFileFn", resolve_proc("WriteFile")),
}
local invalid_handle = ffi.cast("CrosshairGenius_HANDLE", -1)
local cached_data_directory

local function last_error()
	return tonumber(api.get_last_error())
end

local function utf8_to_wide(text)
	local length = api.multi_byte_to_wide_char(CP_UTF8, 0, text, -1, nil, 0)

	if length == 0 then
		error(string.format("Failed to convert text to UTF-16: Windows error %d", last_error()))
	end

	local buffer = ffi.new("CrosshairGenius_WCHAR[?]", length)
	local result = api.multi_byte_to_wide_char(CP_UTF8, 0, text, -1, buffer, length)

	if result == 0 then
		error(string.format("Failed to convert text to UTF-16: Windows error %d", last_error()))
	end

	return buffer
end

local function wide_to_utf8(text)
	local length = api.wide_char_to_multi_byte(CP_UTF8, 0, text, -1, nil, 0, nil, nil)

	if length == 0 then
		error(string.format("Failed to convert text to UTF-8: Windows error %d", last_error()))
	end

	local buffer = ffi.new("char[?]", length)
	local result = api.wide_char_to_multi_byte(CP_UTF8, 0, text, -1, buffer, length, nil, nil)

	if result == 0 then
		error(string.format("Failed to convert text to UTF-8: Windows error %d", last_error()))
	end

	return ffi.string(buffer)
end

local function environment_variable(name)
	local wide_name = utf8_to_wide(name)
	local length = api.get_environment_variable_w(wide_name, nil, 0)

	if length == 0 then
		error(string.format("Environment variable `%s` is not set: Windows error %d", name, last_error()))
	end

	local buffer = ffi.new("CrosshairGenius_WCHAR[?]", length)
	local result = api.get_environment_variable_w(wide_name, buffer, length)

	if result == 0 or result >= length then
		error(string.format("Failed to read environment variable `%s`: Windows error %d", name, last_error()))
	end

	return wide_to_utf8(buffer)
end

local function normalize_relative_path(path)
	if type(path) ~= "string" then
		error(string.format("JSON path must be a string, got %s", type(path)))
	end
	if path == "" then
		error("JSON path must not be empty")
	end
	if path:find("%z") then
		error("JSON path must not contain null bytes")
	end

	local normalized_path = path:gsub("\\", "/")

	if normalized_path:sub(1, 1) == "/" or normalized_path:match("^%a:/") then
		error("JSON path must be relative to the CrosshairGenius data directory")
	end

	for segment in normalized_path:gmatch("[^/]+") do
		if segment == "." or segment == ".." then
			error("JSON path must not contain relative directory segments")
		end
	end

	return normalized_path
end

local function resolve_path(path)
	return filesystem.get_data_directory() .. "/" .. normalize_relative_path(path)
end

local function is_directory(path)
	local attributes = tonumber(api.get_file_attributes_w(utf8_to_wide(path:gsub("/", "\\"))))

	return attributes ~= INVALID_FILE_ATTRIBUTES and math.floor(attributes / FILE_ATTRIBUTE_DIRECTORY) % 2 == 1
end

local function ensure_data_directory()
	local directory = filesystem.get_data_directory()
	local wide_directory = utf8_to_wide(directory:gsub("/", "\\"))

	if api.create_directory_w(wide_directory, nil) ~= 0 then
		return
	end

	local error_code = last_error()

	if error_code ~= ERROR_ALREADY_EXISTS or not is_directory(directory) then
		error(string.format("Failed to create data directory `%s`: Windows error %d", directory, error_code))
	end
end

local function ensure_relative_directory(path)
	ensure_data_directory()

	if not path or path == "" then
		return
	end

	local normalized_path = normalize_relative_path(path)
	local directory = filesystem.get_data_directory()

	for segment in normalized_path:gmatch("[^/]+") do
		directory = directory .. "/" .. segment

		if not is_directory(directory) then
			local wide_directory = utf8_to_wide(directory:gsub("/", "\\"))

			if api.create_directory_w(wide_directory, nil) == 0 then
				local error_code = last_error()

				if error_code ~= ERROR_ALREADY_EXISTS or not is_directory(directory) then
					error(string.format("Failed to create data directory `%s`: Windows error %d", directory, error_code))
				end
			end
		end
	end
end

local function open_file(path, access, share_mode, creation_disposition)
	local windows_path = path:gsub("/", "\\")
	local handle = api.create_file_w(utf8_to_wide(windows_path), access, share_mode, nil, creation_disposition, FILE_ATTRIBUTE_NORMAL, nil)

	if handle == invalid_handle then
		error(string.format("Failed to open JSON file `%s`: Windows error %d", path, last_error()))
	end

	return handle
end

local function close_file(handle, path)
	if api.close_handle(handle) == 0 then
		error(string.format("Failed to close JSON file `%s`: Windows error %d", path, last_error()))
	end
end

local function write_contents(file_path, contents)
	local length = #contents
	local handle = open_file(file_path, GENERIC_WRITE, 0, CREATE_ALWAYS)
	local ok, err = pcall(function ()
		local bytes_written = ffi.new("CrosshairGenius_DWORD[1]")

		if api.write_file(handle, contents, length, bytes_written, nil) == 0 then
			error(string.format("Failed to write JSON file `%s`: Windows error %d", file_path, last_error()))
		end
		if tonumber(bytes_written[0]) ~= length then
			error(string.format("Failed to write complete JSON file `%s`", file_path))
		end
	end)

	if not ok then
		api.close_handle(handle)
		error(err, 0)
	end

	close_file(handle, file_path)
end

filesystem.get_data_directory = function()
	if cached_data_directory then
		return cached_data_directory
	end

	local app_data = environment_variable("APPDATA"):gsub("\\", "/"):gsub("/+$", "")
	local darktide_directory = IS_GDK and "Fatshark/MicrosoftStore/Darktide" or "Fatshark/Darktide"

	cached_data_directory = app_data .. "/" .. darktide_directory .. "/CrosshairGenius"

	return cached_data_directory
end

filesystem.write_json = function(path, data)
	if type(data) ~= "table" then
		error(string.format("JSON data must be a table, got %s", type(data)))
	end

	local encoded = cjson.encode(data)
	local normalized_path = normalize_relative_path(path)
	local relative_directory = normalized_path:match("^(.*)/[^/]+$")
	local file_path = resolve_path(normalized_path)
	local temporary_path = file_path .. ".tmp"
	local length = #encoded

	if length > MAX_DWORD_IO_SIZE then
		error(string.format("JSON data is too large to write: %d bytes", length))
	end

	ensure_relative_directory(relative_directory)
	write_contents(temporary_path, encoded)

	if api.move_file_ex_w(
		utf8_to_wide(temporary_path:gsub("/", "\\")),
		utf8_to_wide(file_path:gsub("/", "\\")),
		MOVEFILE_REPLACE_EXISTING + MOVEFILE_WRITE_THROUGH
	) == 0 then
		local error_code = last_error()
		api.delete_file_w(utf8_to_wide(temporary_path:gsub("/", "\\")))
		error(string.format("Failed to replace JSON file `%s`: Windows error %d", file_path, error_code))
	end
end

filesystem.delete = function(path)
	local file_path = resolve_path(path)

	if api.delete_file_w(utf8_to_wide(file_path:gsub("/", "\\"))) == 0 then
		error(string.format("Failed to delete JSON file `%s`: Windows error %d", file_path, last_error()))
	end
end

local function read_contents(file_path)
	local handle = open_file(file_path, GENERIC_READ, FILE_SHARE_READ, OPEN_EXISTING)
	local ok, result_or_err, content_error = pcall(function ()
		local file_size = ffi.new("long long[1]")

		if api.get_file_size_ex(handle, file_size) == 0 then
			error(string.format("Failed to read JSON file size `%s`: Windows error %d", file_path, last_error()))
		end

		local length = tonumber(file_size[0])

		if length == 0 then
			return nil, string.format("JSON file `%s` is empty", file_path)
		end
		if length > MAX_DWORD_IO_SIZE then
			return nil, string.format("JSON file `%s` is too large to read: %d bytes", file_path, length)
		end

		local buffer = ffi.new("char[?]", length)
		local bytes_read = ffi.new("CrosshairGenius_DWORD[1]")

		if api.read_file(handle, buffer, length, bytes_read, nil) == 0 then
			error(string.format("Failed to read JSON file `%s`: Windows error %d", file_path, last_error()))
		end
		if tonumber(bytes_read[0]) ~= length then
			error(string.format("Failed to read complete JSON file `%s`", file_path))
		end

		return ffi.string(buffer, length)
	end)

	if not ok then
		api.close_handle(handle)
		error(result_or_err, 0)
	end

	close_file(handle, file_path)

	return result_or_err, content_error
end

filesystem.exists = function(path)
	local file_path = resolve_path(path)
	local attributes = tonumber(api.get_file_attributes_w(utf8_to_wide(file_path:gsub("/", "\\"))))

	if attributes == INVALID_FILE_ATTRIBUTES then
		local code = last_error()

		if code == ERROR_FILE_NOT_FOUND or code == ERROR_PATH_NOT_FOUND then
			return false
		end

		error(string.format("Failed to inspect `%s`: Windows error %d", file_path, code))
	end

	return true
end

filesystem.read_json = function(path)
	local file_path = resolve_path(path)
	local contents, content_error = read_contents(file_path)

	if not contents then
		return nil, content_error
	end

	local decode_success, data = pcall(cjson.decode, contents)

	if not decode_success then
		return nil, string.format("Failed to decode JSON file `%s`: %s", file_path, tostring(data))
	end

	if type(data) ~= "table" then
		return nil, string.format("JSON file `%s` must contain a table", file_path)
	end

	return data
end

filesystem.list_json = function(relative_directory)
	local normalized_directory = normalize_relative_path(relative_directory):gsub("/+$", "")

	ensure_relative_directory(normalized_directory)

	local search_path = resolve_path(normalized_directory .. "/*.json")
	local find_data = ffi.new("CrosshairGenius_WIN32_FIND_DATAW[1]")
	local find_handle = api.find_first_file_w(utf8_to_wide(search_path:gsub("/", "\\")), find_data)

	if find_handle == invalid_handle then
		local error_code = last_error()

		if error_code == ERROR_FILE_NOT_FOUND then
			return {}
		end

		error(string.format("Failed to enumerate JSON directory `%s`: Windows error %d", search_path, error_code))
	end

	local paths = {}
	local ok, enum_err = pcall(function ()
		while true do
			local attributes = tonumber(find_data[0].dwFileAttributes)

			if math.floor(attributes / FILE_ATTRIBUTE_DIRECTORY) % 2 == 0 then
				paths[#paths + 1] = normalized_directory .. "/" .. wide_to_utf8(find_data[0].cFileName)
			end

			if api.find_next_file_w(find_handle, find_data) == 0 then
				local error_code = last_error()

				if error_code ~= ERROR_NO_MORE_FILES then
					error(string.format("Failed to enumerate JSON directory `%s`: Windows error %d", search_path, error_code))
				end

				break
			end
		end
	end)

	if not ok then
		api.find_close(find_handle)
		error(enum_err, 0)
	end
	if api.find_close(find_handle) == 0 then
		error(string.format("Failed to close JSON enumeration for `%s`: Windows error %d", search_path, last_error()))
	end

	table.sort(paths)

	return paths
end

return filesystem
