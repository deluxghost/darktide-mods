local ffi = Mods.lua.ffi

if not pcall(ffi.typeof, "MechRuntime_CDEF") then
	ffi.cdef([[
		typedef struct MechRuntime_ResourceKey {
			uint64_t type_hash;
			uint64_t name_hash;
		} MechRuntime_ResourceKey;

		typedef struct MechRuntime_FilterInfo {
			uint32_t state;
			uint32_t batches;
			uint32_t original_count;
			uint32_t kept_count;
		} MechRuntime_FilterInfo;

		uint32_t MechRuntime_AbiVersion(void);
		int32_t MechRuntime_Initialize(char *error, size_t error_capacity);
		int32_t MechRuntime_FilterAttach(
			const void *package_userdata,
			const char *package_name,
			const MechRuntime_ResourceKey *allowlist,
			uint32_t allowlist_count,
			uint64_t *out_ticket,
			char *error,
			size_t error_capacity
		);
		int32_t MechRuntime_FilterPoll(
			uint64_t ticket,
			MechRuntime_FilterInfo *out_info,
			char *error,
			size_t error_capacity
		);
		int32_t MechRuntime_FilterDetach(
			uint64_t ticket,
			char *error,
			size_t error_capacity
		);

		uint32_t MechRuntime_UnitMaterialAbiVersion(void);
		uint32_t MechRuntime_UnitRigAbiVersion(void);
		int32_t MechRuntime_UnitInitialize(char *error, size_t error_capacity);
		int32_t MechRuntime_UnitBegin(const char *recipe, char *error, size_t error_capacity);
		int32_t MechRuntime_UnitPoll(const char *recipe, char *error, size_t error_capacity);
		int32_t MechRuntime_UnitRelease(const char *recipe, char *error, size_t error_capacity);
		int32_t MechRuntime_UnitReleaseSync(const char *recipe, char *error, size_t error_capacity);

		typedef int MechRuntime_CDEF;
	]])
end
