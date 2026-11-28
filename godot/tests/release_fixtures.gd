extends RefCounted

static func write(path: String, contents: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(contents)

static func build(base: String) -> void:
	var package := base.path_join("package")
	var action := {"label":"Read sample", "method":"read_sample"}
	write(package.path_join("manifest.json"), JSON.stringify({"id":"sample_package","name":"Sample Package","entry_scene":"sample.tscn","preview":{"actions":[action]}}))
	write(package.path_join("sample_value.gd"), "class_name ReleaseSampleValue\nextends RefCounted\nstatic func label() -> String:\n\treturn \"ready\"\n")
	write(package.path_join("sample.gd"), "extends Node3D\nfunc read_sample() -> Dictionary:\n\treturn {\"sample\": ReleaseSampleValue.label()}\n")
	var img := Image.create_empty(128,128,false,Image.FORMAT_RGB8)
	img.fill(Color.SEA_GREEN)
	img.save_png(package.path_join("tile.png"))
	var scene := """[gd_scene format=3]
[ext_resource type="Script" path="res://sample.gd" id="ctrl"]
[ext_resource type="Texture2D" path="res://tile.png" id="tile"]
[sub_resource type="StandardMaterial3D" id="paint"]
albedo_texture = ExtResource("tile")
[sub_resource type="BoxMesh" id="block"]
material = SubResource("paint")
[sub_resource type="SphereMesh" id="sphere"]
[node name="Sample" type="Node3D"]
script = ExtResource("ctrl")
[node name="Block" type="MeshInstance3D" parent="."]
mesh = SubResource("block")
[node name="Sphere" type="MeshInstance3D" parent="."]
mesh = SubResource("sphere")
material_override = SubResource("paint")
"""
	write(package.path_join("sample.tscn"),scene)
	write(package.path_join("demo/showcase.tscn"),"[gd_scene format=3]\n[ext_resource type=\"PackedScene\" path=\"res://sample.tscn\" id=\"sample\"]\n[node name=\"Showcase\" instance=ExtResource(\"sample\")]\n")
	var zip := ZIPPacker.new()
	zip.open(base.path_join("package.zip"))
	for path: String in StudioContracts.collect_files_recursive(package):
		zip.start_file(path.trim_prefix(package+"/"))
		zip.write_file(FileAccess.get_file_as_bytes(path))
		zip.close_file()
	zip.close()
	write(base.path_join("control.tscn"),"[gd_scene format=3]\n[node name=\"Panel\" type=\"Control\"]\n")
	write(base.path_join("invalid.tscn"),"[gd_scene format=3]\n[sub_resource type=\"GDScript\" id=\"bad\"]\nscript/source = \"extends Node3D\\nfunc invalid(:\\n\"\n[node name=\"Invalid\" type=\"Node3D\"]\nscript = SubResource(\"bad\")\n")
	write(base.path_join("procedural.tscn"),"""[gd_scene format=3]
[sub_resource type="GDScript" id="build"]
script/source = "extends MeshInstance3D
signal rebuilt
@export var sides: int = 6:
	set(value):
		sides = value
		if mesh:
			mesh.radial_segments = sides
			rebuilt.emit()
"
[sub_resource type="CylinderMesh" id="cylinder"]
radial_segments = 6
[node name="Procedural" type="MeshInstance3D"]
mesh = SubResource("cylinder")
script = SubResource("build")
""")
