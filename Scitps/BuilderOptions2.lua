local ci = peripheral.find("colony_integrator")
local f = fs.open("saida.txt", "w")

local function inspecionar(tbl, indent)
  indent = indent or ""
  if type(tbl) ~= "table" then
    f.writeLine(indent .. tostring(tbl))
    return
  end
  for k, v in pairs(tbl) do
    if type(v) == "table" then
      f.writeLine(indent .. tostring(k) .. " = {")
      inspecionar(v, indent .. "  ")
      f.writeLine(indent .. "}")
    else
      f.writeLine(indent .. tostring(k) .. " = " .. tostring(v))
    end
  end
end

f.writeLine("=== RECURSOS DA OBRA 106 ===")
local ok, res = pcall(ci.getWorkOrderResources, 106)
f.writeLine("Sucesso: " .. tostring(ok))
if type(res) == "table" then
  f.writeLine("Total itens: " .. tostring(#res))
  inspecionar(res)
else
  f.writeLine(tostring(res))
end

if ci.getRequests then
  f.writeLine("\n=== GET REQUESTS (1o ITEM) ===")
  local ok2, reqs = pcall(ci.getRequests)
  f.writeLine("Sucesso: " .. tostring(ok2))
  if type(reqs) == "table" then
    f.writeLine("Total requests: " .. tostring(#reqs))
    inspecionar(reqs)
  end
end

f.close()
print("Pronto! Pode abrir o saida.txt")
