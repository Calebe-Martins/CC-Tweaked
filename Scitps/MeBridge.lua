--v2
-- 1. Busca os periféricos
local monitor = peripheral.find("monitor")
local colony = peripheral.find("colony_integrator") or peripheral.find("colonyIntegrator")
local me = peripheral.find("me_bridge") or peripheral.find("meBridge")

-- 2. Valida cada periférico antes de iniciar o programa
local perifericos = {
  { obj = monitor, nome = "Monitor" },
  { obj = colony,  nome = "Colony Integrator" },
  { obj = me,      nome = "ME Bridge" }
}

for _, item in ipairs(perifericos) do
  if not item.obj then
    print("Erro: " .. item.nome .. " nao encontrado!")
    return
  end
end

-- 3. Configuração do Monitor 5x5
monitor.setTextScale(1) -- Pode usar 0.5 se quiser mais linhas/colunas na tela
local w, h = monitor.getSize()

-- Função auxiliar para escrever com cor e posição exata
local function escrever(x, y, texto, corTexto, corFundo)
  monitor.setCursorPos(x, y)
  if corTexto then monitor.setTextColor(corTexto) end
  if corFundo then monitor.setBackgroundColor(corFundo) end
  monitor.write(texto)
  monitor.setBackgroundColor(colors.black)
  monitor.setTextColor(colors.white)
end

-- Desenha o cabeçalho com o estilo de "Abas" no topo
local function desenharAba(totalPedidos)
  monitor.setBackgroundColor(colors.black)
  monitor.clear()

  -- Barra superior da aba ativa
  escrever(1, 1, string.rep(" ", w), colors.white, colors.gray)
  escrever(2, 1, "[ REQUESTS (" .. totalPedidos .. ") ]", colors.black, colors.cyan)

  -- Cabeçalho da tabela
  escrever(2, 3, "QTD", colors.yellow)
  escrever(8, 3, "ITEM SOLICITADO", colors.yellow)
  escrever(math.floor(w * 0.65), 3, "DESTINO", colors.yellow)
  escrever(1, 4, string.rep("-", w), colors.gray)
end

-- Coleta os pedidos de materiais de todas as obras ativas
local function buscarPedidosColonia()
  local okOrdens, ordens = pcall(colony.getWorkOrders)
  if not okOrdens or type(ordens) ~= "table" then
    return false, ordens
  end

  local listaPedidos = {}

  for _, obra in ipairs(ordens) do
    local okRes, recursos = pcall(ci and ci.getWorkOrderResources or colony.getWorkOrderResources, obra.id)
    if okRes and type(recursos) == "table" then
      for _, r in ipairs(recursos) do
        local nec = r.needs or 0
        local disp = r.available or 0
        local entr = r.delivering or 0
        local falta = nec - (disp + entr)

        if falta > 0 or r.status == "DONT_HAVE" or r.status == "NEED_MORE" then
          table.insert(listaPedidos, {
            count = math.max(falta, 1),
            name = tostring(r.displayName or "Item"),
            target = tostring(obra.displayName or "Obra")
          })
        end
      end
    end
  end

  return true, listaPedidos
end

-- 4. Busca e exibe as requests
local function atualizarRequests()
  local ok, requests = buscarPedidosColonia()

  if not ok or type(requests) ~= "table" then
    desenharAba(0)
    escrever(2, 6, "Erro ao ler obras: " .. tostring(requests), colors.red)
    return
  end

  desenharAba(#requests)

  if #requests == 0 then
    escrever(2, 6, "Nenhum pedido pendente no momento!", colors.lime)
    return
  end

  local linha = 5
  for _, req in ipairs(requests) do
    -- Para de desenhar se chegar no limite inferior do monitor
    if linha > h - 1 then
      escrever(2, h, "... e mais " .. (#requests - (linha - 5)) .. " pedidos ocultos", colors.lightGray)
      break
    end

    local qtd = tostring(req.count or 0) .. "x"
    local item = tostring(req.name or "Desconhecido")
    local destino = tostring(req.target or "-")

    -- Corta textos muito longos para não invadir a próxima coluna
    local maxItemLen = math.floor(w * 0.65) - 9
    if #item > maxItemLen then
      item = item:sub(1, maxItemLen - 2) .. ".."
    end

    local maxDestLen = w - math.floor(w * 0.65)
    if #destino > maxDestLen then
      destino = destino:sub(1, maxDestLen - 2) .. ".."
    end

    escrever(2, linha, qtd, colors.lime)
    escrever(8, linha, item, colors.white)
    escrever(math.floor(w * 0.65), linha, destino, colors.lightBlue)

    linha = linha + 1
  end
end

-- Loop principal de atualização
while true do
  atualizarRequests()
  sleep(5)
end
