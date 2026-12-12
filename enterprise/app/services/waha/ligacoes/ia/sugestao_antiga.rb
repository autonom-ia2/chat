# Até o #3797 a página do agente sugeria ao contratado a saudação com o nome da conta ("de Hub2you"), e quem salvou sem
# mexer gravou esse texto no config.calls.greeting (#3759). A sugestão antiga não é escolha de ninguém: a ligação fala o
# padrão, com a corretora (Waha::Ligacoes::Ia::Ligacao#saudacao), e a gaveta das ligações mostra o mesmo.
#
# Reconhece a sugestão com qualquer nome no meio (o agente pode ter sido renomeado depois) e nos dois idiomas do painel
# (agents.json, SAUDACAO_PADRAO). O texto que a pessoa escreveu, mesmo citando a conta, continua valendo.
module Waha::Ligacoes::Ia::SugestaoAntiga
  MODELOS = [Waha::Ligacoes::Ia::Ligacao::SAUDACAO, 'Hi! This is %<nome>s, from %<empresa>s. How can I help?'].freeze
  SEM_NOME = "\u0000".freeze

  def self.com_a_conta?(texto, conta)
    MODELOS.any? do |modelo|
      antes, depois = format(modelo, nome: SEM_NOME, empresa: conta).squish.split(SEM_NOME)
      texto.length > antes.length + depois.length && texto.start_with?(antes) && texto.end_with?(depois)
    end
  end
end
