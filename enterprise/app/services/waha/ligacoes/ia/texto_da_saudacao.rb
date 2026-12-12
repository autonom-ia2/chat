# A primeira frase da agente de IA na ligação (Waha::Ligacoes::Ia::Ligacao#saudacao): a saudação gravada na página do
# agente (config.calls.greeting) ou o padrão, com o nome do agente e o da empresa.
#
# O contratado fala em nome da corretora que o contratou, nunca da conta da plataforma (#3759): sem o nome dela
# (`nome_corretora` vazio), a saudação sai sem empresa ("Oi! Aqui é Bia. Em que posso ajudar?"), como a sugestão da
# página. O agente comum fala com o nome da conta.
#
# Até o #3797 a página sugeria ao contratado a saudação com o nome da conta ("de Hub2you"), e quem salvou sem mexer
# gravou esse texto. A sugestão antiga não é escolha de ninguém: vale o padrão. Só a sugestão exata (espaços
# normalizados, como no salvamento), nos dois idiomas do painel (agents.json, SAUDACAO_PADRAO), com o nome de agora do
# agente ou o da marca do contratado. O texto que a pessoa escreveu, mesmo citando a conta, continua valendo: na dúvida,
# vale o que está gravado (o agente renomeado depois de salvar fica com o texto).
class Waha::Ligacoes::Ia::TextoDaSaudacao
  PADRAO = 'Oi! Aqui é %<nome>s, de %<empresa>s. Em que posso ajudar?'.freeze
  SEM_EMPRESA = 'Oi! Aqui é %<nome>s. Em que posso ajudar?'.freeze
  SUGESTOES_ANTIGAS = [PADRAO, 'Hi! This is %<nome>s, from %<empresa>s. How can I help?'].freeze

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
    return false if @marca.blank? || empresa == @account.name

    nomes = [@agent.name, @marca['nome_agente']].compact_blank.uniq
    nomes.product(SUGESTOES_ANTIGAS).any? { |nome, modelo| texto == format(modelo, nome: nome, empresa: @account.name).squish }
  end
end
