--v2
local ci = peripheral.find("colony_integrator")
local nome = peripheral.getName(ci)

print("=== FUNCOES ===")
for _, m in ipairs(peripheral.getMethods(nome)) do
  write(m .. " | ")
end
print("\n")

print("=== DADOS DA OBRA ===")
local ordens = ci.getWorkOrders()
if ordens and ordens[1] then
  for k, v in pairs(ordens[1]) do
    print(tostring(k) .. " = " .. tostring(v))
  end
else
  print("Sem obras na fila.")
end
