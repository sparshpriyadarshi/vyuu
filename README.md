# vyuu
a [TUI](https://en.wikipedia.org/wiki/Text-based_user_interface) file viewer made in [Lua](https://www.lua.org/).

![Demo](vyuuluademo.gif)

Move around the file; Perform basic text searching.

---

### Dependencies
- A linux terminal with Lua available
- [luv](https://github.com/luvit/luv) -- [libuv](https://libuv.org/) binding for lua
- [inspect](https://github.com/kikito/inspect.lua)


### Usage
```console
$ lua vyuu.lua my-file
```
or
```console
$ chmod +x vyuu.lua
$ vyuu.lua my-file
```
---

### Blog

Made this with the goal of understanding 2 things...
1. The Lua programming language
2. Terminal UI concepts

So, the eagle eyed will observe unconventional patterns and anti-patterns co-existing in the source; as this is a recreational stream-of-consciousness work of programming in a space I'm new to. Given my learning objectives, tried to stay away from using libraries like curses however realized event polling is tricky and decided to use libuv to keep going. Will I redo this in a compiled language perhaps as a full fledged editor ? M a y b e...  

But for now this works as I intended. 

_Handmade._ 