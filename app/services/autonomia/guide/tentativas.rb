# #4085 — o Guia não gira em falso. Conta, dentro do turno, a mesma tentativa que não avançou: a mesma ação, no mesmo
# registro e com os mesmos campos, ou a mesma leitura. Na quinta seguida, a plataforma não é mais chamada: o modelo
# responde à pessoa, com o próximo passo dela. Deu certo uma vez, a conta recomeça: repetir com sucesso é trabalho.
class Autonomia::Guide::Tentativas
  LIMITE = 5
  # Do último motivo, só o bastante para o modelo dizer o que faltou: a recusa por formato traz o formato inteiro.
  MAX_MOTIVO = 600
  QUAL = %w[id ids title name nome titulo email phone_number identifier short_code attribute_key slug url domain code].freeze
  # `inbox_id`, `user_ids`, `labelIds`: o nome de campo que aponta outro registro, como em `Contexto#nao_lidos`.
  APONTA = %w[_id _ids Id Ids].freeze

  PARE = 'Pare: esta é a quinta vez seguida que você tenta a mesma coisa neste turno, e nenhuma avançou. Não chamei a ' \
         'plataforma, e repetir não vai adiantar. Se outra parte do pedido não depende disto, faça essa parte. Depois ' \
         'responda à pessoa, sem falar em tentativas nem em erro interno: ' \
         'o que já ficou feito neste pedido, se algo ficou; uma frase com o que não deu para fazer; e, em seguida, o ' \
         'PRÓXIMO PASSO dela, que ela consiga dar já. Falta um ' \
         'dado que só ela tem? Pergunte esse dado, e só ele. Falta permissão? Diga o que pedir a quem administra a conta. ' \
         'Dá para fazer na tela? Use mostrar_tela e diga onde tocar.'.freeze

  def initialize
    @seguidas = Hash.new(0)
    @motivos = {}
  end

  # O bloco tenta e devolve o que o modelo vai ler; quem deu certo chama `avancou`, ou `mudou`, lá dentro.
  # O corpo conta pelos campos, não pelos valores: trocar o valor às cegas também é girar em falso. Só o valor que diz QUAL é o
  # registro conta: a quinta etiqueta de uma lista não é a primeira de novo, nem a quinta caixa.
  # `falta_ler`: os ids que nenhuma leitura trouxe. O modelo leu o que faltava? A conta recomeça.
  def tentar(ferramenta, alvo, registro, corpo = {}, falta_ler = {})
    chave = [ferramenta, alvo, em_texto(registro), campos(corpo), em_texto(falta_ler)]
    return "#{PARE} O último motivo foi: #{@motivos[chave]}" if @seguidas[chave] >= LIMITE - 1

    @seguidas[chave] += 1
    @atual = chave
    yield.tap { |saida| @motivos[chave] = saida.to_s.truncate(MAX_MOTIVO) if @seguidas.key?(chave) }
  end

  def avancou = @seguidas.delete(@atual)

  # A conta da pessoa mudou: o que era recusado antes pode dar certo agora, e tudo recomeça. Ler ou preparar não muda nada.
  def mudou = @seguidas.clear

  private

  # 12 e "12" são o mesmo registro, e "12, 34" e "34, 12" são os mesmos registros.
  def em_texto(valores)
    valores.to_h { |nome, valor| [nome.to_s, Array(valor).flat_map { |item| item.to_s.split(',') }.map(&:strip).sort] }
  end

  # Com o envelope aberto: `{ contact: { name: } }` é `contact.name`.
  def campos(corpo)
    corpo.flat_map do |nome, valor|
      valor.is_a?(Hash) ? valor.map { |dentro, dele| "#{nome}.#{campo(dentro, dele)}" } : campo(nome, valor)
    end.sort
  end

  def campo(nome, valor)
    nome = nome.to_s
    QUAL.include?(nome) || nome.end_with?(*APONTA) ? "#{nome}=#{Array(valor).map(&:to_s).sort.join(',')}" : nome
  end
end
