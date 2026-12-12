# A primeira frase da agente de IA na ligação (Waha::Ligacoes::Ia::Ligacao#saudacao): a saudação gravada na página do
# agente (config.calls.greeting) ou o padrão, como se atende telefone no Brasil ("Corretora Exemplo, Bia falando."): sem
# preposição a acertar ("de"/"da") e o cliente ouve primeiro para onde ligou. O contratado fala em nome da corretora que
# o contratou, nunca da conta da plataforma; o agente comum, com o nome da conta (#3759).
#
# Sem o nome da corretora (`nome_corretora` vazio), o contratado fala sem empresa ("Oi, Bia falando. Em que posso
# ajudar?"), como a sugestão da página, que mostra o caminho até o campo.
#
# A sugestão antiga da página ("Oi! Aqui é Ana, de <conta>"), gravada por quem salvou sem mexer, não é saudação própria:
# vale o padrão. Só a sugestão exata (espaços normalizados, como no salvamento), nos dois idiomas do painel (agents.json,
# SAUDACAO_ANTIGA), com o nome de agora do agente ou o da marca do contratado. O texto que a pessoa escreveu, mesmo
# citando a conta, continua valendo: na dúvida, vale o que está gravado (o agente renomeado depois de salvar fica com o
# texto).
class Waha::Ligacoes::Ia::TextoDaSaudacao
  PADRAO = '%<empresa>s, %<nome>s falando. Em que posso ajudar?'.freeze
  SEM_EMPRESA = 'Oi, %<nome>s falando. Em que posso ajudar?'.freeze
  # A sugestão antiga da página (agents.json, SAUDACAO_ANTIGA), nos dois idiomas.
  SUGESTOES_ANTIGAS = ['Oi! Aqui é %<nome>s, de %<empresa>s. Em que posso ajudar?',
                       'Hi! This is %<nome>s, from %<empresa>s. How can I help?'].freeze

  def initialize(agent, account)
    @agent = agent
    @account = account
    @marca = agent.marca_do_contratado
  end

  def texto
    gravada = @agent.ligacoes&.dig('greeting').to_s.squish.presence
    gravada = nil if gravada && sugestao_antiga?(gravada)
    gravada || padrao
  end

  private

  def padrao
    empresa ? format(PADRAO, nome: @agent.name, empresa: empresa) : format(SEM_EMPRESA, nome: @agent.name)
  end

  def empresa
    @marca ? @marca['nome_corretora'].to_s.squish.presence : @account.name
  end

  def sugestao_antiga?(texto)
    nomes = [@agent.name, @marca&.dig('nome_agente')].compact_blank.uniq
    nomes.product(SUGESTOES_ANTIGAS).any? { |nome, modelo| texto == format(modelo, nome: nome, empresa: @account.name).squish }
  end
end
