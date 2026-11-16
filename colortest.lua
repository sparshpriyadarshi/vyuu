#!/usr/bin/lua

--
-- Utility script to pick terminal colors, tested only on ubuntu
--

local function colorize(strVal, backgroundVal, foregroundVal, isBright, isUnderline, isFlashing)
	assert(strVal)
	local sample = ""
	if isBright == 1 then
		sample =
			string.format(
				"\27[1;%d;%dm %s colored as \\27m[<bg>;<fg>m = \\27m[%d;%dm \27[K\27[0m",
				backgroundVal, foregroundVal, strVal, backgroundVal, foregroundVal)
	elseif isBright == 1 and isUnderline == 1 then
		sample =
			string.format(
				"\27[4;1;%d;%dm %s colored as \\27m[<bg>;<fg>m = \\27m[%d;%dm \27[K\27[0m",
				backgroundVal, foregroundVal, strVal, backgroundVal, foregroundVal)
	else
		sample =
			string.format(
				"\27[%d;%dm %s colored as \\27m[<bg>;<fg>m = \\27m[%d;%dm \27[K\27[0m",
				backgroundVal, foregroundVal, strVal, backgroundVal, foregroundVal)
	end
	return sample
end
local function allColors()
	for bg = 40, 47, 1 do
		for fg = 30, 37, 1 do
			print("bla")	
		end
	end
end

function Main()
	print("---Printing color samples---")
	for bg = 40, 47, 1 do
		for fg = 30, 37, 1 do
			print(colorize("Hello World !", bg, fg, 0))
			print(colorize("Hello World bright!", bg, fg, 1))
			print(colorize("Hello World bright underlined!", bg, fg, 1, 1))
		end
	end
	print("---done---")
end

Main()
