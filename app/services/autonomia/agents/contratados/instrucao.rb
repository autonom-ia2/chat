# A INSTRUÇÃO DO AGENTE CONTRATADO, montada a cada turno: lê o arquivo do modelo (o deploy seguinte vale) e troca as
# variáveis pelos dados da marca. #3505: `$horarioDaEquipe` é o horário da equipe e a situação dele agora
# (`HorarioDaEquipe.texto_do_agente`), ou "não informado" para quem ainda não escolheu; a instrução diz o que fazer nos
# dois casos. `$comportamento` é o jeito de atender (consultivo ou objetivo), o padrão para quem ainda não escolheu.
# `$perguntasLigadas`: as perguntas que a corretora ligou além do mínimo (`Contratados::Perguntas`), ou "nenhuma".
# `$ofertasLigadas` (#3569): o que a corretora pediu para o agente oferecer depois do preço, ou "nenhuma".
# Uma passada só e sem regex: o valor inserido nunca é relido, então um nome de
# corretora com `$nomeAgente` dentro não vira outro marcador.
module Autonomia::Agents::Contratados::Instrucao
  VARIAVEIS = {
    '$nomeAgente' => 'nome_agente',
    '$nomeCorretora' => 'nome_corretora',
    '$sobreCorretora' => 'sobre_corretora',
    '$dataDeHoje' => :hoje,
    '$horarioDaEquipe' => :horario,
    '$comportamento' => :comportamento,
    '$perguntasLigadas' => :perguntas,
    '$ofertasLigadas' => :ofertas
  }.freeze
  MAX_NOME = 120
  MAX_SOBRE = 1_000
  DIAS = %w[domingo segunda-feira terça-feira quarta-feira quinta-feira sexta-feira sábado].freeze

  module_function

  # -> o texto pronto; nil para quem não é contratado ou tem modelo fora do catálogo. `arquivo`: outro texto da pasta do
  # modelo, com as mesmas variáveis (o da voz, `da_voz`); o padrão é a instrução do WhatsApp.
  def renderizar(agent, hoje: nil, arquivo: nil)
    modelo = Autonomia::Agents::Contratados.modelo(agent)
    return if modelo.nil?

    marca = Autonomia::Agents::Contratados.marca(agent)
    %w[nome_agente nome_corretora].each do |campo|
      raise Autonomia::Agents::Contratados::DadosIncompletos, campo if marca[campo].to_s.strip.empty?
    end
    hoje ||= Autonomia::FerramentasProntas.fuso_da_conta(agent.account).today
    substituir(modelo[:pasta].join(arquivo || modelo[:arquivo]).read, valores(agent, marca, hoje))
  end

  # A instrução da voz do contratado (#3642): o arquivo de `MODELOS[...][:voz][:instrucao]`, escrito à mão para a
  # ligação, com as variáveis do texto. nil para quem não é contratado ou tem modelo sem ela.
  def da_voz(agent, hoje: nil)
    arquivo = Autonomia::Agents::Contratados.modelo(agent)&.dig(:voz, :instrucao)
    renderizar(agent, hoje: hoje, arquivo: arquivo) if arquivo
  end

  # Os valores das variáveis: os campos da marca, a data, o horário da equipe e o jeito de atender (o padrão no
  # contratado de antes, que não tem um).
  def valores(agent, marca, hoje)
    marca.slice(*VARIAVEIS.values.grep(String)).merge(
      :hoje => data_por_extenso(hoje),
      :horario => Autonomia::Agents::HorarioDaEquipe.texto_do_agente(agent),
      :comportamento => marca['comportamento'].presence || Autonomia::Agents::Contratados::Contratar::COMPORTAMENTO_PADRAO,
      :perguntas => Autonomia::Agents::Contratados::Perguntas.texto_do_agente(agent),
      :ofertas => Autonomia::Agents::Contratados::Perguntas.ofertas_do_agente(agent)
    )
  end

  def substituir(texto, valores)
    saida = +''
    pos = 0
    while (achado = texto.index('$', pos))
      saida << texto[pos...achado]
      marcador = VARIAVEIS.keys.find { |m| texto[achado, m.length] == m }
      if marcador
        saida << valores[VARIAVEIS[marcador]].to_s
        pos = achado + marcador.length
      else
        saida << '$'
        pos = achado + 1
      end
    end
    saida << texto[pos..].to_s
  end

  def data_por_extenso(data)
    "#{data.strftime('%d/%m/%Y')} (#{DIAS[data.wday]})"
  end

  def marcador_dentro?(valor)
    VARIAVEIS.keys.any? { |marcador| valor.to_s.include?(marcador) }
  end
end
