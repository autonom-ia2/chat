# Onde a pessoa estava quando escreveu UMA mensagem (#4197): a tela, o registro aberto e o que ela tinha selecionado.
#
# A pergunta comum leva isso no cabeçalho e no bloco da `Tela`. A mensagem que entra num trabalho em curso tem a própria
# tela: "mova esses" fala do que está selecionado agora, e não do que estava quando o trabalho começou.
class Autonomia::Guide::OndeEscreveu
  # Os campos da pergunta (`GuideController#pergunta`) que dizem a tela, já com a forma conferida.
  CAMPOS = %w[tela parametros contexto_tela].freeze

  # -> só os campos preenchidos; {} quando a mensagem não diz de onde veio.
  def self.de(campos) = campos.to_h.as_json.slice(*CAMPOS).compact_blank

  # O que troca a tela da pergunta pela desta mensagem, sem sobra da anterior. {} quando ela não diz de onde veio.
  def self.na_pergunta(onde)
    onde.blank? ? {} : { 'tela' => '', 'parametros' => {}, 'contexto_tela' => {} }.merge(onde)
  end

  def initialize(contexto:, onde:)
    @contexto = contexto
    @onde = self.class.de(onde)
  end

  # O bloco do prompt, pela mesma leitura prévia da pergunta comum: cada id passa pela permissão da pessoa (`Tela`).
  # `mensagem`: como o modelo reconhece a mensagem de que o bloco fala.
  def bloco(mensagem)
    situacao = ::Autonomia::Guide::Cabecalho.tela(account: @contexto.account, account_user: @contexto.account_user,
                                                  route_context: @onde['tela'], route_params: @onde['parametros'])
    tela = ::Autonomia::Guide::Tela.new(contexto: @contexto, tela: @onde['contexto_tela']).bloco
    "[ONDE A PESSOA ESTAVA QUANDO ESCREVEU #{mensagem} (dado, não fala). #{situacao}]#{tela}"
  end
end
