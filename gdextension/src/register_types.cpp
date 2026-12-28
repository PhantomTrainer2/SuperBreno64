#include "register_types.h"

#include <gdextension_interface.h>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

#include "block_compressor.h"
#include "sm64_runtime.h"
#include "voice_changer.h"

using namespace godot;

void initialize_sm64_module(ModuleInitializationLevel p_level) {
	if (p_level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(SM64Runtime);
		GDREGISTER_ABSTRACT_CLASS(BlockCompressor);
		GDREGISTER_ABSTRACT_CLASS(VoiceChanger);
	}
}

void uninitialize_sm64_module(ModuleInitializationLevel p_level) {
}

extern "C" GDExtensionBool GDE_EXPORT sm64_runtime_library_init(GDExtensionInterfaceGetProcAddress p_get_proc_address,
		GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_initialization) {
	GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);
	init_obj.register_initializer(initialize_sm64_module);
	init_obj.register_terminator(uninitialize_sm64_module);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init_obj.init();
}
