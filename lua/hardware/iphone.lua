--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[=[
lua/hardware/iphone.lua — Backwards-compatible facade loading the modular lua/iphone/* submodules.
]=]

require("iphone.core")
require("iphone.device")
require("iphone.battery")
require("iphone.network")
require("iphone.storage")
