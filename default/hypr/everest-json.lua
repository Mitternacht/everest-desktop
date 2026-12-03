-- Minimal JSON for the compositor's Lua, which ships none. Encodes the plain
-- tables everest_actions returns and decodes the argument objects callers pass
-- as JSON text. Arrays are tables whose keys are exactly 1..n; an empty table
-- encodes as {} unless it is marked with M.array().

local M = {}

M.null = setmetatable({}, { __tostring = function() return "null" end })

local array_marker = {}
local array_meta = { [array_marker] = true }

function M.array(list)
  return setmetatable(list or {}, array_meta)
end

local function is_array(value)
  local meta = getmetatable(value)
  if meta and meta[array_marker] then
    return true
  end
  local count = 0
  for key in pairs(value) do
    if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then
      return false
    end
    count = count + 1
  end
  return count > 0 and count == #value
end

local escapes = {
  ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f",
  ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t",
}

local function encode_string(value)
  return '"' .. value:gsub('[%c"\\]', function(char)
    return escapes[char] or string.format("\\u%04x", char:byte())
  end) .. '"'
end

local encode

local function encode_number(value)
  if value ~= value or value == math.huge or value == -math.huge then
    return "null"
  end
  if math.type(value) == "integer" or (value % 1 == 0 and math.abs(value) < 2 ^ 53) then
    return string.format("%d", value)
  end
  return string.format("%.14g", value)
end

encode = function(value, depth)
  depth = depth or 0
  if depth > 64 then
    error("json: nesting too deep")
  end
  local kind = type(value)
  if value == nil or value == M.null then
    return "null"
  elseif kind == "boolean" then
    return value and "true" or "false"
  elseif kind == "number" then
    return encode_number(value)
  elseif kind == "string" then
    return encode_string(value)
  elseif kind == "table" then
    local parts = {}
    if is_array(value) then
      for index = 1, #value do
        parts[index] = encode(value[index], depth + 1)
      end
      return "[" .. table.concat(parts, ",") .. "]"
    end
    local keys = {}
    for key in pairs(value) do
      if type(key) == "string" then
        table.insert(keys, key)
      end
    end
    -- Sorted, so the same state always reads back as the same text.
    table.sort(keys)
    for _, key in ipairs(keys) do
      table.insert(parts, encode_string(key) .. ":" .. encode(value[key], depth + 1))
    end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  error("json: cannot encode a " .. kind)
end

M.encode = function(value)
  return encode(value, 0)
end

-- Decoding --------------------------------------------------------------------

local function decode_error(text, position, message)
  error(string.format("json: %s at character %d", message, position), 0)
end

local function skip(text, position)
  return text:find("[^ \t\r\n]", position) or #text + 1
end

local function utf8_char(code)
  return utf8.char(code)
end

local decode_value

local function decode_string(text, position)
  local parts = {}
  local index = position + 1
  while true do
    local char = text:sub(index, index)
    if char == "" then
      decode_error(text, index, "unterminated string")
    elseif char == '"' then
      return table.concat(parts), index + 1
    elseif char == "\\" then
      local escape = text:sub(index + 1, index + 1)
      local simple = ({ ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" })[escape]
      if simple then
        table.insert(parts, simple)
        index = index + 2
      elseif escape == "u" then
        local hex = text:sub(index + 2, index + 5)
        if not hex:match("^%x%x%x%x$") then
          decode_error(text, index, "bad unicode escape")
        end
        local code = tonumber(hex, 16)
        index = index + 6
        -- A surrogate pair spells one character beyond the basic plane.
        if code >= 0xD800 and code <= 0xDBFF and text:sub(index, index + 1) == "\\u" then
          local low = tonumber(text:sub(index + 2, index + 5), 16)
          if low and low >= 0xDC00 and low <= 0xDFFF then
            code = 0x10000 + (code - 0xD800) * 0x400 + (low - 0xDC00)
            index = index + 6
          end
        end
        table.insert(parts, utf8_char(code))
      else
        decode_error(text, index, "bad escape")
      end
    elseif char:byte() < 32 then
      decode_error(text, index, "control character in string")
    else
      local stop = text:find('["\\%c]', index) or #text + 1
      table.insert(parts, text:sub(index, stop - 1))
      index = stop
    end
  end
end

local function decode_number(text, position)
  local number = text:match("^-?%d+%.?%d*[eE]?[-+]?%d*", position)
  if not number or number == "" or number == "-" then
    decode_error(text, position, "bad number")
  end
  local value = math.tointeger(tonumber(number)) or tonumber(number)
  if value == nil then
    decode_error(text, position, "bad number")
  end
  return value, position + #number
end

decode_value = function(text, position, depth)
  if depth > 64 then
    decode_error(text, position, "nesting too deep")
  end
  position = skip(text, position)
  local char = text:sub(position, position)
  if char == "{" then
    local object = {}
    position = skip(text, position + 1)
    if text:sub(position, position) == "}" then
      return object, position + 1
    end
    while true do
      if text:sub(position, position) ~= '"' then
        decode_error(text, position, "expected a key")
      end
      local key
      key, position = decode_string(text, position)
      position = skip(text, position)
      if text:sub(position, position) ~= ":" then
        decode_error(text, position, "expected ':'")
      end
      object[key], position = decode_value(text, position + 1, depth + 1)
      position = skip(text, position)
      local separator = text:sub(position, position)
      if separator == "}" then
        return object, position + 1
      elseif separator ~= "," then
        decode_error(text, position, "expected ',' or '}'")
      end
      position = skip(text, position + 1)
    end
  elseif char == "[" then
    local list = M.array()
    position = skip(text, position + 1)
    if text:sub(position, position) == "]" then
      return list, position + 1
    end
    while true do
      local item
      item, position = decode_value(text, position, depth + 1)
      table.insert(list, item == nil and M.null or item)
      position = skip(text, position)
      local separator = text:sub(position, position)
      if separator == "]" then
        return list, position + 1
      elseif separator ~= "," then
        decode_error(text, position, "expected ',' or ']'")
      end
      position = position + 1
    end
  elseif char == '"' then
    return decode_string(text, position)
  elseif text:sub(position, position + 3) == "true" then
    return true, position + 4
  elseif text:sub(position, position + 4) == "false" then
    return false, position + 5
  elseif text:sub(position, position + 3) == "null" then
    return nil, position + 4
  elseif char:match("[-%d]") then
    return decode_number(text, position)
  end
  decode_error(text, position, "unexpected '" .. char .. "'")
end

function M.decode(text)
  if type(text) ~= "string" then
    error("json: expected text", 0)
  end
  local value, position = decode_value(text, 1, 0)
  position = skip(text, position)
  if position <= #text then
    decode_error(text, position, "trailing characters")
  end
  return value
end

return M
