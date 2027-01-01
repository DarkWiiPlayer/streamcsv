--- Low-level stream-based functions to parse CSV data.
-- @module streamcsv.read

local read = {}

local Q = ('"'):byte()

local CR, LF = ("\r\n"):byte(1, 2)

-- Use LF as the cursor position for both newline formats.
local function separators(sep)
	if not sep then return "\n," end
	if #sep == 3 and sep:sub(1, 2) == "\r\n" then return sep:sub(2) end
	return sep
end

local function nextchunk(consume)
	if not consume then return nil end
	local chunk = consume()
	while chunk == "" do chunk = consume() end
	return chunk
end

-- Only strip CR when the next byte really is the row separator. It may
-- have come from the previous chunk, so check the assembled field.
local function unquoted(value, current, last, rowsep)
	if last and rowsep == LF and current:byte(last) == LF and value:byte(-1) == CR then
		value = value:sub(1, -2)
	end
	return value, current, last
end

--- Parses an un-quoted CSV field.
--- @param current string The (sub-)string that is currently being parsed
--- @param first integer The first unparsed index in current
--- @param sep string Separator pair
--- @param consume fun():string A function that returns the next substring
--- @return string field The main result of the function
--- @return string|nil current The current string snippet returned by `consume`
--- @return number|nil next The next index to be parsed
function read.ufield(current, first, sep, consume)
	first = first or 1
	sep = separators(sep)
	local rowsep = sep:byte()
	sep = "["..sep.."]"
	local last = current:find(sep, first)
	if not last then
		local new = consume and consume()
		if new then
			local buffer = {current:sub(first, -1)}
			current = new
			while current do
				first = 1
				last = current:find(sep, first)
				if last then
					table.insert(buffer, current:sub(1, last-1))
					break
				end
				table.insert(buffer, current)
				current = consume()
			end
			return unquoted(table.concat(buffer), current, last, rowsep)
		else
			return current:sub(first, -1)
		end
	end
	return unquoted(current:sub(first,last-1), current, last, rowsep)
end

--- Parses a quoted CSV field.
--- @param current string The (sub-)string that is currently being parsed
--- @param first number The first unparsed index in current
--- @param consume fun():string A function that returns the next substring
--- @return string field The main result of the function
--- @return string|nil current The current string snippet returned by `consume`
--- @return integer|nil next The next index to be parsed
function read.qfield(current, first, consume)
	first = first or 1
	local q = Q
	if first > #current then
		current = nextchunk(consume)
		if not current then error("End of CSV stream inside quoted field") end
		first = 2
	else
		first = first+1 -- Skip initial quote
	end
	-- Special case for when
	-- a) quoted field contains no escaped quotes
	-- b) field ends before more data has to be consumed
	local easy = current:find('"', first, true)
	if easy == #current and not consume then return current:sub(first, easy-1) end
	if easy and easy < #current and current:byte(easy+1) ~= q then
		return current:sub(first, easy-1), current, easy+1
	end

	local buffer = {}
	::find::
	local quote = current:find('"', first, true)
	if not quote then
		table.insert(buffer, current:sub(first, -1))
		current = nextchunk(consume)
		if current then
			first = 1
			goto find
		end
	else
		if quote < #current then
			if current:byte(quote+1, quote+1) == q then
				table.insert(buffer, current:sub(first, quote--[[Include first quote]]))
				first = quote+2
				goto find
			else
				table.insert(buffer, current:sub(first, quote-1))
				return table.concat(buffer), current, quote+1
			end
		else
			table.insert(buffer, current:sub(first, quote-1--[[Don't include quote]]))
			current = nextchunk(consume)
			if current then
				if current:byte() == q then
					table.insert(buffer, '"')
					first = 2
					goto find
				else
					return table.concat(buffer), current, 1
				end
			else
				return table.concat(buffer)
			end
		end
	end
	error("End of CSV stream inside quoted field")
end

--- Parses any CSV field.
-- Redirects to the correct field-parsing function depending on whether the
-- field starts with a quote.
--- @param current string The (sub-)string that is currently being parsed
--- @param first number The first unparsed index in current
--- @param sep string Separator pair
--- @param consume fun():string A function that returns the next substring
--- @return string field The main result of the function
--- @return string|nil current The current string snippet returned by `consume`
--- @return number|nil next The next index to be parsed
function read.field(current, first, sep, consume)
	first = first or 1
	if first > #current then
		current, first = nextchunk(consume), 1
		if not current then return "" end
	end
	if current:byte(first) ~= Q then
		return read.ufield(current, first, sep, consume)
	end

	local value, chunk, pos = read.qfield(current, first, consume)
	-- CR after a closing quote is outside the field. Keep the cursor on
	-- the LF, just as for unquoted fields, even if it starts a new chunk.
	if pos and chunk:byte(pos) == CR then
		sep = separators(sep)
		if sep:byte() ~= LF or sep:byte(2) == CR then return value, chunk, pos end
		if pos == #chunk and consume then
			local following = nextchunk(consume)
			if not following then return value end
			if following:byte() == LF then return value, following, 1 end
			return value, "\r"..following, 1
		elseif chunk:byte(pos+1) == LF then
			pos = pos + 1
		end
	end
	return value, chunk, pos
end

--- Parses lines of CSV items.
--- @param current string The (sub-)string that is currently being parsed
--- @param first integer The first unparsed index in current
--- @param sep string Separator pair
--- @param consume fun():string A function that returns the next substring
--- @return string[]|nil record The next record, or nil at end of input
--- @return string|nil current The current string snippet returned by `consume`
--- @return integer|nil next The next index to be parsed
function read.record(current, first, sep, consume)
	first = first or 1
	if first > #current then
		current, first = nextchunk(consume), 1
		if not current then return nil end
	end
	local record = {}
	local field
	sep = separators(sep)
	local rsep = sep:byte(1, 1)
	while first do
		field, current, first = read.field(current, first, sep, consume)
		table.insert(record, field)
		if first then
			if current:byte(first, first) == rsep then
				break
			end
			first = first + 1
		end
	end
	return record, current, first
end

--- Parses entire CSV files.
-- A "files" being a collection of recods, not in the sense of the Filesystem.
--- @param current string The (sub-)string that is currently being parsed
--- @param first integer The first unparsed index in current
--- @param sep string Separator pair
--- @param consume fun():string A function that returns the next substring
--- @return string[][] file The main result of the function
function read.file(current, first, sep, consume)
	first = first or 1
	local file = {}
	local record
	while first do
		record, current, first = read.record(current, first, sep, consume)
		if record then table.insert(file, record) end
		if first then
			first = first + 1
		end
	end
	return file
end

return read
