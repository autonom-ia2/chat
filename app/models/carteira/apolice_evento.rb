# Uma linha da história de uma apólice (E4, #2897): chegou pela planilha, foi corrigida, cancelada. `quando` é a hora
# do fato; `user` é quem fez (nulo: o sistema); `campaign_import` é a importação que causou. `valores` guarda o que a
# tela mostra do evento e `mudancas`, o antes e o depois de cada campo. Sem account_id: o evento é da apólice e sai com
# ela, pela chave em cascata. O banco não lista os tipos (crescem a cada etapa); a lista fica aqui, inteira.
class Carteira::ApoliceEvento < ApplicationRecord
  self.table_name = 'carteira_apolice_eventos'

  # Todos os passos que o catálogo da tela nomeia (`HISTORIA.TIPOS` de relacionamentosCarteira.json, já com os do
  # protótipo da carteira, #2937), de uma vez: cada etapa passa a gravar os dela sem mexer nesta lista.
  # E4: chegou pela planilha (a primeira vez e de novo, com o que mudou), foi corrigido na tela, cancelado, voltou a
  # ativo, ganhou o PDF e ficou sem ele.
  DA_E4 = %w[chegou_planilha chegou_de_novo corrigido cancelado voltou_a_ativo pdf_anexado pdf_tirado].freeze
  # E5 a E9: a renovação no funil, a proposta, os avisos ao cliente, a apólice nova e a chegada pelo conector.
  # `desfez_desfecho` (E5, #2898): alguém desfez o "renovou" ou o "não renovou"; `valores.anterior` diz qual era.
  # `renovacao_card_nasceu` (E5, #2898): o card de renovação do seguro nasceu; `valores.funil` é o funil em que nasceu,
  # `valores.cuida`, o nome de quem cuida, e `valores.cuida_id`, o id. Só a renovação grava este tipo: a rotina conta
  # com ele para não repetir o card.
  DAS_PROXIMAS = %w[
    chegou_agger card_nasceu respondeu_algo_mudou proposta_pronta proposta_enviada cliente_respondeu endosso renovou
    nao_renovou nao_renovou_outro apolice_nova cotacao_pedida proposta_enviada_sozinha proposta_nao_saiu aviso_nao_saiu
    algo_mudou_nao_saiu palavras_nao_saiu proposta_pedida proposta_anexada palavras_enviadas parcela_avisada
    desfez_desfecho renovacao_card_nasceu
  ].freeze
  # E6 (#2899): chegou por PDF (Trazer por PDFs) e chegou de novo por PDF, com o que mudou (Trazer por PDFs, ou o PDF
  # anexado na gaveta em que a pessoa escolheu usar o que o PDF diz). `valores.leitura` é o lote que trouxe.
  # `chegou_de_fora` (E6.5): o seguro que a pessoa tem em outra corretora foi guardado pelo PDF; `valores.lembrete` diz se
  # a pessoa quis o lembrete da renovação, e `valores.leitura`, a leitura de que ele nasceu.
  DA_E6 = %w[chegou_pdf chegou_de_novo_pdf chegou_de_fora].freeze
  # E8.1 (#3043): a cotação leu o PDF que já estava no seguro para achar os dados do segurado. `valores.vigencia` é a
  # vigência da leitura (uma por vigência); nenhum valor lido vai para a história.
  DA_E8 = %w[dados_lidos_pdf].freeze
  # #3175: o PDF que a busca no conector guardou foi lido e completou o que estava vazio (Carteira::Conector::LerPdf).
  # `mudancas` é o que ele completou; `valores.recusa`, por que não deu para ler; `valores.leitura`, a busca.
  DO_CONECTOR = %w[pdf_lido].freeze
  # #4143: o lembrete da renovação saiu para o cliente. `valores.marco` é 30, 15 ou 7 (dias antes do fim), `valores.vigencia`, o
  # fim de que ele fala, e `valores.mensagem_id`, a mensagem. O que o WhatsApp recusou depois vira `aviso_nao_saiu`.
  DO_AVISO_AO_CLIENTE = %w[aviso_renovacao_enviado].freeze
  # #4148: na conversa, a equipe disse de quem é o seguro, e que o PDF dele é só dele. A frase é de `SEGURO_COM_A_EQUIPE.HISTORIA`.
  DA_EQUIPE = %w[cliente_confirmado pdf_confirmado].freeze
  TIPOS = (DA_E4 + DAS_PROXIMAS + DA_E6 + DA_E8 + DO_CONECTOR + DO_AVISO_AO_CLIENTE + DA_EQUIPE).freeze

  belongs_to :apolice, class_name: 'Carteira::Apolice', inverse_of: :eventos
  belongs_to :user, optional: true
  belongs_to :campaign_import, optional: true

  validates :tipo, inclusion: { in: TIPOS }
  validates :quando, presence: true
end
