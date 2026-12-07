local me = peripheral.find("me_bridge") or peripheral.find("meBridge")
local ci = peripheral.find("colony_integrator") or peripheral.find("colonyIntegrator")

local f = fs.open("debug_ae_colony.txt", "w")

f.writeLine("=== 1. TESTE ME BRIDGE ===")
if me then
  f.writeLine("Online: " .. tostring(me.isOnline and me.isOnline()))
  f.writeLine("Conectado: " .. tostring(me.isConnected and me.isConnected()))
  local okDirt, dirt = pcall(me.getItem, { name = "minecraft:dirt" })
  f.writeLine("getItem(minecraft:dirt): " .. textutils.serialise(dirt))
else
  f.writeLine("ME Bridge nao encontrado!")
end

f.writeLine("\n=== 2. TESTE COLONY INTEGRATOR ===")
if ci then
  local okOrd, ordens = pcall(ci.getWorkOrders)
  if okOrd and type(ordens) == "table" and #ordens > 0 then
    f.writeLine("Primeira obra: " .. textutils.serialise(ordens[1]))
    local okRes, res = pcall(ci.getWorkOrderResources, ordens[1].id)
    if okRes and type(res) == "table" and #res > 0 then
      f.writeLine("\nPrimeiro recurso da obra:")
      f.writeLine(textutils.serialise(res[1]))
      if res[2] then
        f.writeLine("\nSegundo recurso da obra:")
        f.writeLine(textutils.serialise(res[2]))
      end
    else
      f.writeLine("Erro/vazio ao ler recursos: " .. tostring(res))
    end
  else
    f.writeLine("Nenhuma obra encontrada na fila.")
  end
else
  f.writeLine("Colony Integrator nao encontrado!")
end

f.close()
print("Pronto! Arquivo 'debug_ae_colony.txt' gerado com sucesso.")
