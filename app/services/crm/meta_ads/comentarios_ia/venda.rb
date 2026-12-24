# Vender na conversa (#4010): a dona escreve no post o que vende, e a atendente de IA do Direct atende quem quer comprar.
#
# - Ativa: quem vende, onde e quando. A régua única da tela e do turno.
# - LerOTexto: o preço e o link do texto da dona, letra por letra.
# - ComoEntra e Comecar: quem atende o Direct depois do "Começar a vender", e o botão. NaTela: o que o painel do post mostra.
# - Trechos (e Ditos): preço e link saem na conversa iguais ao texto dela.
# - Resposta (e Fontes): a resposta do turno, conferida antes de sair. DepoisDaFala: o que só vale com a fala entregue.
# - Contexto: o que a atendente recebe em cada turno, e QuemRecebe: quem da equipe pode ser avisado.
# - Avisar (e DirectParadoJob): o sino e o celular da equipe. NoWhatsapp: o WhatsApp que a pessoa deixou.
# - Retomada: pede o WhatsApp dela antes de o prazo do Direct acabar.
# - Registrar: o que cada resposta contou da pessoa (Crm::MetaAdsCommentSale).
module Crm::MetaAds::ComentariosIa::Venda
  # A chave da conta. O nome só é escrito aqui e no config/features.yml.
  FLAG = 'meta_ads_venda_na_conversa'.freeze
  # Em `config` do agente que a venda criou: a impressão digital da instrução com que ele nasceu. Só o servidor grava
  # (AgentsController::RESERVED_CONFIG_KEYS).
  MARCA = 'venda'.freeze

  module_function

  def impressao(instrucao)
    Digest::SHA256.hexdigest(instrucao.to_s)
  end

  # Quem começa e quem para de vender: um de cada vez, até o fim da transação de quem chama. São duas travas, sempre nesta ordem, para um não
  # prender o outro: a da caixa (Atendente.travar_a_caixa!), quando se sabe qual é, e a do post ou anúncio (Painel#travar_o_cuidado!).
  def travar!(nome)
    chave = ActiveRecord::Base.sanitize_sql_array(['SELECT pg_advisory_xact_lock(hashtext(?))', "comentarios_ia/venda/#{nome}"])
    ActiveRecord::Base.connection.execute(chave)
  end
end
