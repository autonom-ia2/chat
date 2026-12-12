# Até o #3797 a página do agente sugeria ao contratado a saudação com o nome da conta ("de Hub2you"), e quem salvou sem
# mexer gravou esse texto no config.calls.greeting (#3759). A sugestão antiga não é escolha de ninguém: a ligação fala o
# padrão, com a corretora (Waha::Ligacoes::Ia::Ligacao#saudacao), e a gaveta das ligações mostra o mesmo.
#
# Reconhece só a sugestão exata (espaços normalizados, como no salvamento), nos dois idiomas do painel (agents.json,
# SAUDACAO_PADRAO), com o nome de agora do agente ou o da marca do contratado. O texto que a pessoa escreveu, mesmo citando
# a conta, continua valendo: na dúvida, vale o que está gravado (o agente renomeado depois de salvar fica com o texto).
module Waha::Ligacoes::Ia::SugestaoAntiga
  MODELOS = [Waha::Ligacoes::Ia::Ligacao::SAUDACAO, 'Hi! This is %<nome>s, from %<empresa>s. How can I help?'].freeze

  def self.com_a_conta?(texto, conta, nomes)
    nomes.compact_blank.uniq.product(MODELOS).any? { |nome, modelo| texto == format(modelo, nome: nome, empresa: conta).squish }
  end
end
