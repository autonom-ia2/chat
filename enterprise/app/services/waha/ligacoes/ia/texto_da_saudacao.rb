# A primeira frase da agente de IA na ligação (Waha::Ligacoes::Ia::Ligacao#saudacao): a saudação gravada na página do
# agente (config.calls.greeting) ou o padrão. O contratado atende como se atende telefone no Brasil ("Corretora Exemplo,
# Bia falando."): sem preposição a acertar ("de"/"da") e o cliente ouve primeiro para onde ligou. O agente comum fica com
# a frase de sempre ("Oi! Aqui é Ana, de <conta>."): trocá-la para todos é decisão de produto à parte (#3759).
#
# O contratado fala em nome da corretora que o contratou, nunca da conta da plataforma (#3759): sem o nome dela
# (`nome_corretora` vazio), a saudação sai sem empresa ("Oi, Bia falando. Em que posso ajudar?"), como a sugestão da
# página, que mostra o caminho até o campo. O agente comum fala com o nome da conta.
#
# Até o #3797 a página sugeria ao contratado a saudação com o nome da conta ("de Hub2you"), e quem salvou sem mexer
# gravou esse texto. A sugestão antiga não é escolha de ninguém: vale o padrão. Só a sugestão exata (espaços
# normalizados, como no salvamento), nos dois idiomas do painel (agents.json, SAUDACAO_PADRAO), com o nome de agora do
# agente ou o da marca do contratado. O texto que a pessoa escreveu, mesmo citando a conta, continua valendo: na dúvida,
# vale o que está gravado (o agente renomeado depois de salvar fica com o texto).
class Waha::Ligacoes::Ia::TextoDaSaudacao
  PADRAO = 'Oi! Aqui é %<nome>s, de %<empresa>s. Em que posso ajudar?'.freeze
  DO_CONTRATADO = '%<empresa>s, %<nome>s falando. Em que posso ajudar?'.freeze
  SEM_EMPRESA = 'Oi, %<nome>s falando. Em que posso ajudar?'.freeze
  # A sugestão da página do agente comum (agents.json, SAUDACAO_PADRAO), nos dois idiomas.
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
    return format(PADRAO, nome: @agent.name, empresa: @account.name) unless @marca
    return format(SEM_EMPRESA, nome: @agent.name) unless empresa

    format(DO_CONTRATADO, nome: @agent.name, empresa: empresa)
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
