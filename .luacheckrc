-- luacheck config: `luacheck .` from this folder
std = "lua54"
max_line_length = 120
exclude_files = {"tools/*", "dist/*", "build/*", "tests/originals/*"}
files["mod/**/*.lua"] = {read_globals = {"vh"}}
files["mod/stage-ac-*.lua"] = {max_line_length = false}
files["mod/main.lua"] = {globals = {"vh"}}
files["tests/**/*.lua"] = {globals = {"fake", "vh", "GEARED"}, read_globals = {"test", "eq", "ok", "fails"}, max_line_length = false}
