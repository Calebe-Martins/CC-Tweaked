local bridge = peripheral.find("me_bridge") or peripheral.find("meBridge")

if not bridge then
    print("Erro: ME Bridge nao encontrado!")
    return
end

local f = fs.open("saida_me.txt", "w")
local nomePeriferico = peripheral.getName(bridge)

-- Sua funcao recursiva com trava de profundidade para nao travar em tabelas gigantes
local function inspecionar(tbl, indent, maxProfundidade, nivelAtual)
    indent = indent or ""
    maxProfundidade = maxProfundidade or 4
    nivelAtual = nivelAtual or 1

    if type(tbl) ~= "table" then
        f.writeLine(indent .. tostring(tbl))
        return
    end

    if nivelAtual > maxProfundidade then
        f.writeLine(indent .. "... [limite de profundidade]")
        return
    end

    local contador = 0
    for k, v in pairs(tbl) do
        contador = contador + 1
        -- Limita a 5 elementos por lista para o arquivo nao ficar com 50MB se seu ME tiver milhares de itens
        if type(k) == "number" and contador > 5 then
            f.writeLine(indent .. "... [e mais " .. tostring(#tbl - 5) .. " itens ocultos]")
            break
        end

        if type(v) == "table" then
            f.writeLine(indent .. tostring(k) .. " = {")
            inspecionar(v, indent .. "  ", maxProfundidade, nivelAtual + 1)
            f.writeLine(indent .. "}")
        else
            f.writeLine(indent .. tostring(k) .. " = " .. tostring(v) .. " (" .. type(v) .. ")")
        end
    end
end

-- 1. Lista todas as funcoes brutas disponiveis
local funcoes = peripheral.getMethods(nomePeriferico)
table.sort(funcoes)

f.writeLine("=== PERIFERICO: " .. nomePeriferico .. " ===")
f.writeLine("Total de metodos: " .. #funcoes)
for _, fn in ipairs(funcoes) do
    f.writeLine(" - " .. fn .. "()")
end

-- 2. Testa automaticamente todas as funcoes de leitura sem argumentos
f.writeLine("\n==========================================")
f.writeLine("=== DUMP DE RETORNO DAS FUNCOES DE LEITURA ===")
f.writeLine("==========================================")

for _, fn in ipairs(funcoes) do
    -- Filtra apenas funcoes de consulta segura (evita disparar crafts ou exportacoes acidentais)
    if fn:match("^get") or fn:match("^list") or fn:match("^is") then
        f.writeLine("\n>>> " .. fn .. "()")
        local ok, res = pcall(bridge[fn])
        f.writeLine("Sucesso: " .. tostring(ok))
        
        if ok then
            if type(res) == "table" then
                f.writeLine("Tipo: table | Tamanho (#): " .. tostring(#res))
                inspecionar(res, "  ")
            else
                f.writeLine("Retorno: " .. tostring(res) .. " (" .. type(res) .. ")")
            end
        else
            -- Se der erro, geralmente a propria mensagem do Advanced Peripherals diz quais argumentos faltaram!
            f.writeLine("Erro/Assinatura: " .. tostring(res))
        end
    end
end

f.close()
print("Diagnostico finalizado! Abra o 'saida_me.txt' para ver os dados e assinaturas.")
