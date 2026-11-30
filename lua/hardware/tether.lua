--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[=[
lua/hardware/tether.lua — Backwards-compatible facade loading the modular lua/tether/* submodules.
]=]

require("tether.core")
require("tether.state")
require("tether.continuity")
