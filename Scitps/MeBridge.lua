--v3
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
monitor.setTextScale(1)
local w, h = monitor.getSize()

-- Estado atual da aba selecionada ("BUILD" ou "UPGRADE")
local abaAtual = "BUILD"

-- Guarda as áreas clicáveis das abas e dos cards
local areaAbaBuild = {}
local areaAbaUpgrade = {}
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

-- Desenha o cabeçalho com as abas clicáveis [ BUILD ] e [ UPGRADE ]
local function desenharHeader(qtdBuild, qtdUpgrade)
  preencherCaixa(1, 1, w, 3, colors.blue)

  -- Título da colônia na linha 1
  local nomeColonia = (colony.getColonyName and colony.getColonyName()) or "PAINEL DA COLONIA"
  escrever(2, 1, nomeColonia:upper(), colors.white, colors.blue)

  -- Calcula dimensões das duas abas na linha 3
  local txtBuild = " BUILD (" .. qtdBuild .. ") "
  local txtUpgrade = " UPGRADE (" .. qtdUpgrade .. ") "

  local xBuild = 2
  local xUpgrade = xBuild + #txtBuild + 2

  -- Registra coordenadas clicáveis das abas (linhas 2 e 3 para facilitar o toque)
  areaAbaBuild = { x1 = xBuild, x2 = xBuild + #txtBuild - 1, y1 = 2, y2 = 3 }
  areaAbaUpgrade = { x1 = xUpgrade, x2 = xUpgrade + #txtUpgrade - 1, y1 = 2, y2 = 3 }

  -- Desenha Aba BUILD
  local corFundoBuild = (abaAtual == "BUILD") and colors.green or colors.gray
  local corTextoBuild = (abaAtual == "BUILD") and colors.white or colors.lightGray
  preencherCaixa(xBuild, 2, #txtBuild, 2, corFundoBuild)
  escrever(xBuild, 3, txtBuild, corTextoBuild, corFundoBuild)

  -- Desenha Aba UPGRADE
  local corFundoUpg = (abaAtual == "UPGRADE") and colors.cyan or colors.gray
  local corTextoUpg = (abaAtual == "UPGRADE") and colors.black or colors.lightGray
  preencherCaixa(xUpgrade, 2, #txtUpgrade, 2, corFundoUpg)
  escrever(xUpgrade, 3, txtUpgrade, corTextoUpg, corFundoUpg)
end

-- Barra inferior padrão
local function desenharFooter(texto)
  preencherCaixa(1, h, w, 1, colors.gray)
  escrever(2, h, texto, colors.lightGray, colors.gray)
end

-- Renderiza a tela principal com os cards da aba selecionada
local function atualizarTela()
  local ok, ordens = pcall(colony.getWorkOrders)
  if not ok or type(ordens) ~= "table" then
    ordens = {}
  end

  local qtdBuild, qtdUpgrade = contarObras(ordens)

  monitor.setBackgroundColor(colors.black)
  monitor.clear()

  desenharHeader(qtdBuild, qtdUpgrade)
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

        -- Guarda área clicável do card para o próximo passo (detalhes/materiais)
        table.insert(cardsClicaveis, {
          y1 = y,
          y2 = y + 1,
          obra = obra
        })

        -- Fundo do card
        preencherCaixa(2, y, cardLarg, 2, colors.gray)

        -- Badge de Nível no canto direito
        local badge = " NV " .. nivel .. " "
        local corBadge = (abaAtual == "BUILD") and colors.green or colors.cyan
        local corTxtBadge = (abaAtual == "BUILD") and colors.white or colors.black
        escrever(2 + cardLarg - #badge, y, badge, corTxtBadge, corBadge)

        -- Nome da obra (cortado se passar do limite)
        local maxNome = cardLarg - #badge - 2
        if #nome > maxNome then
          nome = nome:sub(1, maxNome - 2) .. ".."
        end
        escrever(3, y, nome, colors.white, colors.gray)

        -- Linha 2 do card: Status do Builder
        if obra.isClaimed then
          local fase = tostring(obra.stage or "EM ANDAMENTO")
          escrever(3, y + 1, "> Em obra (" .. fase .. ")", colors.yellow, colors.gray)
        else
          escrever(3, y + 1, "> Aguardando builder", colors.orange, colors.gray)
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
    desenharFooter("Aba: " .. abaAtual .. " | +" .. ocultas .. " obras abaixo")
  else
    desenharFooter("Toque nas abas acima para alternar")
  end
end

-- Helper para verificar clique dentro de uma área
local function clicouEm(tx, ty, area)
  return area.x1 and tx >= area.x1 and tx <= area.x2 and ty >= area.y1 and ty <= area.y2
end

-- Loop principal: escuta toques no monitor e atualiza a cada 5s
atualizarTela()
local timerId = os.startTimer(5)

while true do
  local event, p1, p2, p3 = os.pullEvent()

  if event == "monitor_touch" then
    local tx, ty = p2, p3

    if clicouEm(tx, ty, areaAbaBuild) and abaAtual ~= "BUILD" then
      abaAtual = "BUILD"
      atualizarTela()
    elseif clicouEm(tx, ty, areaAbaUpgrade) and abaAtual ~= "UPGRADE" then
      abaAtual = "UPGRADE"
      atualizarTela()
    end

  elseif event == "timer" and p1 == timerId then
    atualizarTela()
    timerId = os.startTimer(5)
  end
end
