-- painel_colonia-v5.lua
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

-- Lado onde o bau de teste esta encostado no ME Bridge
-- Opcoes: "up", "down", "north", "south", "east", "west"
local LADO_BAU = "up"

-- 3. Configuração do Monitor 5x5
monitor.setTextScale(1)
local w, h = monitor.getSize()

-- Estados da navegação
local telaAtual = "ABAS" -- "ABAS" ou "DETALHE"
local abaAtual = "BUILD" -- "BUILD" ou "UPGRADE"
local obraSelecionada = nil
local msgStatusEnvio = nil

-- Guarda as áreas clicáveis
local areaAbaBuild = {}
local areaAbaUpgrade = {}
local areaVoltar = {}
local areaEnviarTudo = {}
local cardsClicaveis = {}
local botoesItemClicaveis = {}

-- Helper para preencher blocos de cor
local function preencherCaixa(x, y, larg, alt, cor)
  if larg <= 0 or alt <= 0 then return end
  monitor.setBackgroundColor(cor)
  for linha = 0, alt - 1 do
    monitor.setCursorPos(x, y + linha)
    monitor.write(string.rep(" ", larg))
  end
end

-- Helper para escrever texto posicionado com preenchimento opcional
local function escrever(x, y, texto, corTexto, corFundo)
  monitor.setCursorPos(x, y)
  if corTexto then monitor.setTextColor(corTexto) end
  if corFundo then monitor.setBackgroundColor(corFundo) end
  monitor.write(texto)
  monitor.setBackgroundColor(colors.black)
  monitor.setTextColor(colors.white)
end

-- Helper para verificar clique dentro de uma área
local function clicouEm(tx, ty, area)
  return area and area.x1 and tx >= area.x1 and tx <= area.x2 and ty >= area.y1 and ty <= area.y2
end

-- Extrai o ID tecnico do item da tabela do Colony Integrator
local function obterItemId(recurso)
  if type(recurso.item) == "table" and recurso.item.name then
    return recurso.item.name
  elseif type(recurso.item) == "string" then
    return recurso.item
  elseif recurso.name then
    return recurso.name
  end
  return nil
end

-- Consulta o ME Bridge para saber a situacao de um item
local function checarStatusAE2(itemId, qtdFalta)
  if not itemId then return "SEM_ID", 0 end
  local filtro = { name = itemId }
  local okItem, noEstoque = pcall(me.getItem, filtro)
  local qtdAE = (okItem and type(noEstoque) == "table" and noEstoque.amount) or 0

  if qtdAE >= qtdFalta then
    return "OK", qtdAE
  elseif qtdAE > 0 then
    return "PARCIAL", qtdAE
  elseif me.isCrafting and me.isCrafting(filtro) then
    return "CRAFTING", 0
  elseif me.isCraftable and me.isCraftable(filtro) then
    return "CRAFT", 0
  else
    return "S/PAT", 0
  end
end

-- Exporta um unico item para o bau encostado no ME Bridge
local function exportarItemParaBau(itemId, qtdDesejada)
  if not itemId or qtdDesejada <= 0 then return 0 end
  local okItem, noEstoque = pcall(me.getItem, { name = itemId })
  local qtdAE = (okItem and type(noEstoque) == "table" and noEstoque.amount) or 0
  local qtdEnviar = math.min(qtdAE, qtdDesejada)

  if qtdEnviar <= 0 then return 0 end

  local okExp, enviados = pcall(me.exportItem, { name = itemId, count = qtdEnviar }, LADO_BAU)
  if okExp and type(enviados) == "number" then
    return enviados
  end
  return 0
end

-- Exporta todos os itens disponiveis da lista para o bau
local function exportarTodosParaBau(listaItens)
  local tiposEnviados = 0
  local totalUnidades = 0

  for _, req in ipairs(listaItens) do
    local exp = exportarItemParaBau(req.itemId, req.count)
    if exp > 0 then
      tiposEnviados = tiposEnviados + 1
      totalUnidades = totalUnidades + exp
    end
  end

  if tiposEnviados > 0 then
    return string.format("Enviado: %d tipos (%d un.)", tiposEnviados, totalUnidades)
  else
    return "Nenhum item disponivel no AE2!"
  end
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

-- Barra inferior padrão
local function desenharFooter(texto)
  preencherCaixa(1, h, w, 1, colors.gray)
  escrever(2, h, texto, colors.lightGray, colors.gray)
end

-- Cabeçalho da Tela Principal (com Abas BUILD e UPGRADE)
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

-- Cabeçalho da Tela de Detalhes (com botão VOLTAR)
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
local function desenharTelaAbas(limpar)
  if limpar then
    monitor.setBackgroundColor(colors.black)
    monitor.clear()
  end

  local ok, ordens = pcall(colony.getWorkOrders)
  if not ok or type(ordens) ~= "table" then
    ordens = {}
  end

  local qtdBuild, qtdUpgrade = contarObras(ordens)
  desenharHeaderAbas(qtdBuild, qtdUpgrade)
  cardsClicaveis = {}

  -- Limpa apenas a area de conteudo (sem apagar header/footer para evitar piscar)
  preencherCaixa(1, 4, w, h - 4, colors.black)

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

-- Lista atual de itens faltantes da obra selecionada
local itensFaltandoAtuais = {}

-- TELA 2: Detalhes da Obra Clicada + Envio para Bau
local function desenharTelaDetalhe(limpar)
  if not obraSelecionada then
    telaAtual = "ABAS"
    desenharTelaAbas(true)
    return
  end

  if limpar then
    monitor.setBackgroundColor(colors.black)
    monitor.clear()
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

  local nomeObra = tostring(obraSelecionada.displayName or "Obra")
  local nivelObra = tostring(obraSelecionada.targetLevel or obraSelecionada.level or "?")
  desenharHeaderDetalhe(nomeObra .. " (Nv." .. nivelObra .. ")")

  areaEnviarTudo = {}
  botoesItemClicaveis = {}
  itensFaltandoAtuais = {}

  -- CASO 1: Obra SEM Builder atribuído
  if not obraSelecionada.isClaimed then
    preencherCaixa(1, 4, w, h - 4, colors.black)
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

  -- CASO 2: Obra COM Builder trabalhando -> Consulta recursos e AE2 primeiro
  local okRes, recursos = pcall(colony.getWorkOrderResources, obraSelecionada.id)

  if okRes and type(recursos) == "table" then
    for _, r in ipairs(recursos) do
      local nec = r.needs or 0
      local disp = r.available or 0
      local entr = r.delivering or 0
      local falta = nec - (disp + entr)

      if falta > 0 or r.status == "DONT_HAVE" or r.status == "NEED_MORE" then
        falta = math.max(falta, 1)
        local itemId = obterItemId(r)
        local statusAE, qtdAE = checarStatusAE2(itemId, falta)

        table.insert(itensFaltandoAtuais, {
          itemId = itemId,
          count = falta,
          name = tostring(r.displayName or "Item"),
          statusAE = statusAE,
          qtdAE = qtdAE
        })
      end
    end
  end

  -- Barra superior de status + Botao ENVIAR TUDO (3 linhas de altura: 4, 5 e 6)
  preencherCaixa(1, 4, w, 3, colors.black)
  local fase = tostring(obraSelecionada.stage or "EM ANDAMENTO")
  escrever(2, 4, "Builder: " .. fase, colors.lime, colors.black)

  if msgStatusEnvio then
    escrever(2, 5, msgStatusEnvio, colors.cyan, colors.black)
  else
    escrever(2, 5, "Bau destino: " .. LADO_BAU:upper(), colors.lightGray, colors.black)
  end

  if #itensFaltandoAtuais > 0 then
    local txtBtn = " ENVIAR TUDO "
    local bx = w - #txtBtn
    areaEnviarTudo = { x1 = bx, x2 = w - 1, y1 = 4, y2 = 6 }
    preencherCaixa(bx, 4, #txtBtn, 3, colors.green)
    escrever(bx, 5, txtBtn, colors.white, colors.green)
  end

  -- Cabeçalho da tabela na linha 7 e separador na linha 8
  local colStatusX = math.floor(w * 0.56)
  local colAcaoX = w - 7

  preencherCaixa(1, 7, w, 1, colors.black)
  escrever(2, 7, "QTD", colors.yellow)
  escrever(7, 7, "ITEM", colors.yellow)
  escrever(colStatusX, 7, "AE2", colors.yellow)
  escrever(colAcaoX, 7, "ACAO", colors.yellow)
  escrever(1, 8, string.rep("-", w), colors.gray)

  -- Limpa somente a area das linhas da tabela (da linha 9 ate h-1)
  preencherCaixa(1, 9, w, h - 9, colors.black)

  if #itensFaltandoAtuais == 0 then
    escrever(2, 10, "Nenhum material pendente no momento!", colors.lime)
    desenharFooter("Obra abastecida | Toque em VOLTAR")
    return
  end

  local linha = 9
  for _, req in ipairs(itensFaltandoAtuais) do
    if linha > h - 1 then
      escrever(2, h, "... e mais " .. (#itensFaltandoAtuais - (linha - 9)) .. " itens ocultos", colors.lightGray)
      break
    end

    local qtd = tostring(req.count) .. "x"
    local item = req.name
    local st = req.statusAE
    local corSt = colors.red

    if st == "OK" then
      corSt = colors.lime
    elseif st == "PARCIAL" then
      st = req.qtdAE .. "/" .. req.count
      corSt = colors.yellow
    elseif st == "CRAFTING" then
      corSt = colors.yellow
    elseif st == "CRAFT" then
      corSt = colors.cyan
    end

    local maxItemLen = colStatusX - 8
    if #item > maxItemLen then
      item = item:sub(1, maxItemLen - 2) .. ".."
    end

    escrever(2, linha, qtd, colors.lime)
    escrever(7, linha, item, colors.white)
    escrever(colStatusX, linha, st, corSt)

    -- Botao individual ENVIAR ao lado de cada item disponivel no AE2
    if req.qtdAE > 0 then
      local txtInd = "ENVIAR"
      escrever(colAcaoX, linha, txtInd, colors.black, colors.lime)
      table.insert(botoesItemClicaveis, {
        x1 = colAcaoX,
        x2 = colAcaoX + #txtInd - 1,
        y1 = linha,
        y2 = linha,
        item = req
      })
    else
      escrever(colAcaoX + 2, linha, "--", colors.gray)
    end

    linha = linha + 1
  end

  if linha <= h - 1 then
    desenharFooter("Toque em ENVIAR para testar no bau")
  end
end

-- Função central de renderização
local function renderizar(limpar)
  if telaAtual == "ABAS" then
    desenharTelaAbas(limpar)
  else
    desenharTelaDetalhe(limpar)
  end
end

-- Loop principal
renderizar(true)
local timerId = os.startTimer(5)

while true do
  local event, p1, p2, p3 = os.pullEvent()

  if event == "monitor_touch" then
    local tx, ty = tonumber(p2), tonumber(p3)

    if telaAtual == "ABAS" then
      if clicouEm(tx, ty, areaAbaBuild) and abaAtual ~= "BUILD" then
        abaAtual = "BUILD"
        renderizar(false)
      elseif clicouEm(tx, ty, areaAbaUpgrade) and abaAtual ~= "UPGRADE" then
        abaAtual = "UPGRADE"
        renderizar(false)
      else
        for _, card in ipairs(cardsClicaveis) do
          if clicouEm(tx, ty, card) then
            obraSelecionada = card.obra
            msgStatusEnvio = nil
            telaAtual = "DETALHE"
            renderizar(true)
            break
          end
        end
      end

    elseif telaAtual == "DETALHE" then
      if clicouEm(tx, ty, areaVoltar) then
        obraSelecionada = nil
        msgStatusEnvio = nil
        telaAtual = "ABAS"
        renderizar(true)
      elseif clicouEm(tx, ty, areaEnviarTudo) then
        msgStatusEnvio = exportarTodosParaBau(itensFaltandoAtuais)
        renderizar(false)
      else
        for _, btn in ipairs(botoesItemClicaveis) do
          if clicouEm(tx, ty, btn) then
            local exp = exportarItemParaBau(btn.item.itemId, btn.item.count)
            if exp > 0 then
              msgStatusEnvio = string.format("Enviado: %dx %s", exp, btn.item.name)
            else
              msgStatusEnvio = "Falha ao enviar " .. btn.item.name
            end
            renderizar(false)
            break
          end
        end
      end
    end

  elseif event == "timer" and p1 == timerId then
    renderizar(false)
    timerId = os.startTimer(5)
  end
end
