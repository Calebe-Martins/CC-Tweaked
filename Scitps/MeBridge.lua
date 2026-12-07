-- v4
-- 1. Busca os perifericos
local monitor = peripheral.find("monitor")
local colony = peripheral.find("colony_integrator") or peripheral.find("colonyIntegrator")
local me = peripheral.find("me_bridge") or peripheral.find("meBridge")

-- 2. Valida cada periferico antes de iniciar o programa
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

-- 3. Configuracao do Monitor 5x5
monitor.clear()
monitor.setTextScale(1)
local w, h = monitor.getSize()

-- Estados da navegacao
local telaAtual = "ABAS" -- "ABAS" ou "DETALHE"
local abaAtual = "BUILD" -- "BUILD" ou "UPGRADE"
local obraSelecionada = nil

-- Guarda as areas clicaveis
local areaAbaBuild = {}
local areaAbaUpgrade = {}
local areaVoltar = {}
local cardsClicaveis = {}

-- Helper para preencher blocos de cor
local function preencherCaixa(x, y, larg, alt, cor)
  monitor.setBackgroundColor(cor)
  for linha = 0, alt - 1 do
    monitor.setCursorPos(x, y + linha)
    monitor.write(string.rep(" ", larg))
  end
end

-- Helper para escrever texto posicionado
local function escrever(x, y, texto, corTexto, corFundo)
  monitor.setCursorPos(x, y)
  if corTexto then monitor.setTextColor(corTexto) end
  if corFundo then monitor.setBackgroundColor(corFundo) end
  monitor.write(texto)
  monitor.setBackgroundColor(colors.black)
  monitor.setTextColor(colors.white)
end

-- Helper para verificar clique dentro de uma area
local function clicouEm(tx, ty, area)
  if not area or not area.y1 then return false end
  local xOk = (not area.x1) or (tx >= area.x1 and tx <= area.x2)
  local yOk = (ty >= area.y1 and ty <= area.y2)
  return xOk and yOk
end

-- Conta quantas obras existem em cada categoria
local function contarObras(ordens)
  local builds, upgrades = 0, 0
  for _, obra in ipairs(ordens) do
    local t = tostring(obra.type or ""):upper()
    if t == "BUILD" then
      builds = builds + 1
    elseif t == "UPGRADE" then
      upgrades = upgrades + 1
    end
  end
  return builds, upgrades
end

-- Barra inferior padrao
local function desenharFooter(texto)
  preencherCaixa(1, h, w, 1, colors.gray)
  escrever(2, h, texto, colors.lightGray, colors.gray)
end

-- Cabecalho da Tela Principal (com Abas BUILD e UPGRADE)
local function desenharHeaderAbas(qtdBuild, qtdUpgrade)
  preencherCaixa(1, 1, w, 3, colors.blue)

  local nomeColonia = (colony.getColonyName and colony.getColonyName()) or "PAINEL DA COLONIA"
  escrever(2, 1, nomeColonia:upper(), colors.white, colors.blue)

  local txtBuild = " BUILD (" .. qtdBuild .. ") "
  local txtUpgrade = " UPGRADE (" .. qtdUpgrade .. ") "

  local xBuild = 2
  local xUpgrade = xBuild + #txtBuild + 2

  areaAbaBuild = { x1 = xBuild, x2 = xBuild + #txtBuild - 1, y1 = 2, y2 = 3 }
  areaAbaUpgrade = { x1 = xUpgrade, x2 = xUpgrade + #txtUpgrade - 1, y1 = 2, y2 = 3 }

  local corFundoBuild = (abaAtual == "BUILD") and colors.green or colors.gray
  local corTextoBuild = (abaAtual == "BUILD") and colors.white or colors.lightGray
  preencherCaixa(xBuild, 2, #txtBuild, 2, corFundoBuild)
  escrever(xBuild, 3, txtBuild, corTextoBuild, corFundoBuild)

  local corFundoUpg = (abaAtual == "UPGRADE") and colors.cyan or colors.gray
  local corTextoUpg = (abaAtual == "UPGRADE") and colors.black or colors.lightGray
  preencherCaixa(xUpgrade, 2, #txtUpgrade, 2, corFundoUpg)
  escrever(xUpgrade, 3, txtUpgrade, corTextoUpg, corFundoUpg)
end

-- Cabecalho da Tela de Detalhes (com botao VOLTAR)
local function desenharHeaderDetalhe(titulo)
  preencherCaixa(1, 1, w, 3, colors.blue)

  local maxTit = w - 11
  if #titulo > maxTit then
    titulo = titulo:sub(1, maxTit - 2) .. ".."
  end
  escrever(2, 2, titulo, colors.white, colors.blue)

  areaVoltar = { x1 = w - 8, x2 = w, y1 = 1, y2 = 3 }
  preencherCaixa(w - 8, 1, 9, 3, colors.red)
  escrever(w - 6, 2, "VOLTAR", colors.white, colors.red)
end

-- TELA 1: Lista de obras nas abas BUILD / UPGRADE
local function desenharTelaAbas()
  local ok, ordens = pcall(colony.getWorkOrders)
  if not ok or type(ordens) ~= "table" then
    ordens = {}
  end

  local qtdBuild, qtdUpgrade = contarObras(ordens)

  monitor.setBackgroundColor(colors.black)
  monitor.clear()

  desenharHeaderAbas(qtdBuild, qtdUpgrade)
  cardsClicaveis = {}

  local y = 5
  local encontrou = false
  local ocultas = 0

  for _, obra in ipairs(ordens) do
    local tipoObra = tostring(obra.type or ""):upper()

    if tipoObra == abaAtual then
      encontrou = true
      if y + 1 >= h then
        ocultas = ocultas + 1
      else
        local nome = tostring(obra.displayName or "Construcao")
        local nivel = tostring(obra.targetLevel or obra.level or "?")
        local cardLarg = w - 2

        -- Area clicavel cobrindo toda a largura da linha do card (evita erro de borda)
        table.insert(cardsClicaveis, {
          x1 = 1,
          x2 = w,
          y1 = y,
          y2 = y + 1,
          obra = obra
        })

        preencherCaixa(2, y, cardLarg, 2, colors.gray)

        local badge = " NV " .. nivel .. " "
        local corBadge = (abaAtual == "BUILD") and colors.green or colors.cyan
        local corTxtBadge = (abaAtual == "BUILD") and colors.white or colors.black
        escrever(2 + cardLarg - #badge, y, badge, corTxtBadge, corBadge)

        local maxNome = cardLarg - #badge - 2
        if #nome > maxNome then
          nome = nome:sub(1, maxNome - 2) .. ".."
        end
        escrever(3, y, nome, colors.white, colors.gray)

        if obra.isClaimed then
          local fase = tostring(obra.stage or "EM ANDAMENTO")
          escrever(3, y + 1, "> Em obra (" .. fase .. ") [Ver]", colors.yellow, colors.gray)
        else
          escrever(3, y + 1, "> Aguardando builder [Ver]", colors.orange, colors.gray)
        end

        y = y + 3
      end
    end
  end

  if not encontrou then
    local msg = "Nenhuma obra de " .. abaAtual .. " na fila"
    escrever(math.floor((w - #msg) / 2) + 1, math.floor(h / 2), msg, colors.gray, colors.black)
  end

  if ocultas > 0 then
    desenharFooter("Toque na obra | +" .. ocultas .. " abaixo")
  else
    desenharFooter("Toque em uma obra para abrir")
  end
end

-- TELA 2: Detalhes da Obra Clicada
local function desenharTelaDetalhe()
  if not obraSelecionada then
    telaAtual = "ABAS"
    desenharTelaAbas()
    return
  end

  -- Atualiza os dados da obra selecionada em tempo real
  local okOrdens, ordens = pcall(colony.getWorkOrders)
  if okOrdens and type(ordens) == "table" then
    for _, o in ipairs(ordens) do
      if o.id == obraSelecionada.id then
        obraSelecionada = o
        break
      end
    end
  end

  monitor.setBackgroundColor(colors.black)
  monitor.clear()

  local nomeObra = tostring(obraSelecionada.displayName or "Obra")
  local nivelObra = tostring(obraSelecionada.targetLevel or obraSelecionada.level or "?")
  desenharHeaderDetalhe(nomeObra .. " (Nv." .. nivelObra .. ")")

  -- CASO 1: Obra SEM Builder atribuido
  if not obraSelecionada.isClaimed then
    local boxLarg = w - 4
    local boxY = math.floor(h / 2) - 2
    preencherCaixa(3, boxY, boxLarg, 5, colors.gray)

    local tituloAviso = "AGUARDANDO BUILDER"
    escrever(math.floor((w - #tituloAviso) / 2) + 1, boxY + 1, tituloAviso, colors.orange, colors.gray)

    local msg1 = "Nenhum builder esta trabalhando nesta obra."
    if #msg1 > boxLarg - 2 then
      msg1 = "Nenhum builder atribuido!"
    end
    escrever(math.floor((w - #msg1) / 2) + 1, boxY + 3, msg1, colors.white, colors.gray)

    desenharFooter("Toque em VOLTAR para retornar")
    return
  end

  -- CASO 2: Obra COM Builder trabalhando -> Mostra a tabela de materiais faltando
  local fase = tostring(obraSelecionada.stage or "EM ANDAMENTO")
  escrever(2, 5, "Builder ativo: " .. fase, colors.lime, colors.black)

  -- Cabecalho da tabela
  escrever(2, 7, "QTD", colors.yellow)
  escrever(8, 7, "ITEM SOLICITADO", colors.yellow)
  escrever(math.floor(w * 0.65), 7, "STATUS", colors.yellow)
  escrever(1, 8, string.rep("-", w), colors.gray)

  local okRes, recursos = pcall(colony.getWorkOrderResources, obraSelecionada.id)
  local faltando = {}

  if okRes and type(recursos) == "table" then
    for _, r in ipairs(recursos) do
      local nec = r.needs or 0
      local disp = r.available or 0
      local entr = r.delivering or 0
      local falta = nec - (disp + entr)

      if falta > 0 or r.status == "DONT_HAVE" or r.status == "NEED_MORE" then
        table.insert(faltando, {
          count = math.max(falta, 1),
          name = tostring(r.displayName or "Item"),
          status = (entr > 0) and "A caminho" or "Faltando"
        })
      end
    end
  end

  if #faltando == 0 then
    escrever(2, 10, "Nenhum material pendente no momento!", colors.lime)
    desenharFooter("Obra abastecida | Toque em VOLTAR")
    return
  end

  local linha = 9
  for _, req in ipairs(faltando) do
    if linha > h - 1 then
      escrever(2, h, "... e mais " .. (#faltando - (linha - 9)) .. " itens ocultos", colors.lightGray)
      break
    end

    local qtd = tostring(req.count) .. "x"
    local item = req.name
    local st = req.status

    local maxItemLen = math.floor(w * 0.65) - 9
    if #item > maxItemLen then
      item = item:sub(1, maxItemLen - 2) .. ".."
    end

    escrever(2, linha, qtd, colors.lime)
    escrever(8, linha, item, colors.white)
    escrever(math.floor(w * 0.65), linha, st, (st == "A caminho") and colors.cyan or colors.orange)

    linha = linha + 1
  end

  if linha <= h - 1 then
    desenharFooter("Total faltando: " .. #faltando .. " itens")
  end
end

-- Funcao central de renderizacao
local function renderizar()
  if telaAtual == "ABAS" then
    desenharTelaAbas()
  else
    desenharTelaDetalhe()
  end
end

-- Loop principal
renderizar()
local timerId = os.startTimer(5)

while true do
  local event, p1, p2, p3 = os.pullEvent()

  if event == "monitor_touch" then
    local tx, ty = tonumber(p2), tonumber(p3)

    if telaAtual == "ABAS" then
      if clicouEm(tx, ty, areaAbaBuild) then
        if abaAtual ~= "BUILD" then
          abaAtual = "BUILD"
          renderizar()
        end
      elseif clicouEm(tx, ty, areaAbaUpgrade) then
        if abaAtual ~= "UPGRADE" then
          abaAtual = "UPGRADE"
          renderizar()
        end
      else
        for _, card in ipairs(cardsClicaveis) do
          if ty >= card.y1 and ty <= card.y2 then
            obraSelecionada = card.obra
            telaAtual = "DETALHE"
            renderizar()
            break
          end
        end
      end

    elseif telaAtual == "DETALHE" then
      if clicouEm(tx, ty, areaVoltar) then
        obraSelecionada = nil
        telaAtual = "ABAS"
        renderizar()
      end
    end

  elseif event == "timer" and p1 == timerId then
    renderizar()
    timerId = os.startTimer(5)
  end
end
