local mon = peripheral.find("monitor")
local ci = peripheral.find("colony_integrator")

if not mon or not ci then
    print("Erro: Monitor ou Colony Integrator nao encontrado!")
    return
end

mon.setTextScale(0.5)

local function escreverLinha(texto, cor)
    local _, y = mon.getCursorPos()
    local _, alturaMax = mon.getSize()
    if y > alturaMax then return end
    mon.setTextColor(cor or colors.white)
    mon.setCursorPos(1, y)
    mon.write(texto)
    mon.setCursorPos(1, y + 1)
end

while true do
    mon.setBackgroundColor(colors.black)
    mon.clear()
    mon.setCursorPos(1, 1)
    
    local ordens = ci.getWorkOrders()
    
     escreverLinha("=== ORDENS DE OBRA (" .. #ordens .. ") ===", colors.yellow)
     escreverLinha("")
     
     if #ordens == 0 then
         escreverLinha("Nenhuma obra na fila no momento.", colors.gray)
     else
         for i, obra in ipairs(ordens) do
             local titulo = obra.buildingName or obra.type or "Obra"
             escreverLinha("#" .. i .. " - " .. tostring(titulo), colors.lime)
             
             for chave, valor in pairs(obra) do
                 local textoValor = type(valor) == "table" and textutils.serialise(valor, {compact = true}) or tostring(valor)
                 escreverLinha("  " .. tostring(chave) .. ": " .. textoValor, colors.white)
             end
             
             escreverLinha(string.rep("-", 30), colors.gray)
         end
     end
 sleep(5)
end
