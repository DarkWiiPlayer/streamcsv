csv = require 'streamcsv'

describe 'CRLF records', ->
	it 'leaves the cursor on the line feed', ->
		field, current, first = csv.read.ufield "one\r\ntwo"
		assert.equal "one", field
		assert.equal 5, first
		assert.equal "two", current\sub first+1

	it 'accepts mixed line endings and a final record without a terminator', ->
		rows = {{"a", "b"}, {"c", "d"}, {"e", ""}}
		assert.same rows, csv.file "a,b\r\nc,d\ne,"
		assert.same rows, csv.read.file "a,b\r\nc,d\ne,\r\n"

	it 'preserves data carriage returns and custom record separators', ->
		assert.same {{"a\rb", "c\r"}, {"d\r", "e"}}, csv.file 'a\rb,"c\r"\r\nd\r,e\r\n'
		assert.same {{"a", "b\r"}}, csv.file "a;b\r|", {rowsep: "|", colsep: ";"}

	it 'parses quoted fields and CRLF across chunk boundaries', ->
		text = 'one,"two\r\nlines"\r\n"escaped""quote","last"\r\nthree,\r\n'
		for width = 1, #text
			pos = 1
			consume = ->
				return nil if pos > #text
				chunk = text\sub pos, pos+width-1
				pos += width
				chunk
			rows = csv.read.file "", 1, nil, consume
			assert.same {{"one", "two\r\nlines"}, {'escaped"quote', "last"}, {"three", ""}}, rows

	it 'strips CR from headers and quoted row endings with a custom column separator', ->
		rows = csv.file 'name;value\r\nx;"y"\r\n', {header: true, colsep: ";"}
		assert.equal 1, #rows
		assert.equal "x", rows[1].name
		assert.equal "y", rows[1].value

	it 'accepts an explicit CRLF row separator when reading and writing', ->
		text = csv.write.file {{a: "1", b: "2"}, {a: "3", b: "4"}}, {"a", "b"}, "\r\n;"
		assert.equal "a;b\r\n1;2\r\n3;4", text
		assert.same {{"a", "b"}, {"1", "2"}, {"3", "4"}}, csv.read.file text, 1, "\r\n;"
		rows = csv.file text, {header: true, rowsep: "\r\n", colsep: ";"}
		assert.equal "4", rows[2].b

	it 'quotes data CRs so a write and read round trip preserves them', ->
		rows = {{"a", "b\r"}, {"c", "d"}}
		text = csv.write.file rows
		assert.equal 'a,"b\r"\nc,d', text
		assert.same rows, csv.file text
