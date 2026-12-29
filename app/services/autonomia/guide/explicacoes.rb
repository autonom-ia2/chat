# Todas as explicações da plataforma que valem para esta conta, para a IA escolher a que responde ao pedido (#4082).
#
# A busca traz 12 e era ela quem escolhia: se a certa ficava de fora, o modelo nem sabia que ela existia. Agora ele vê os
# títulos de todas e abre as que quiser pelo número (`abrir_explicacao`). As 12 continuam vindo prontas, como ajuda.
#
# Sai do manual em arquivo, o mesmo de onde a base de busca é gravada, já sem o que a instalação desligou
# (`FluxosLigados`). Aqui sai também o recurso desligado na conta. O que é de outro perfil fica, num grupo à parte: a
# pessoa pode perguntar como se faz, e a resposta é quem faz.
class Autonomia::Guide::Explicacoes
  Explicacao = Struct.new(:numero, :titulo, :texto, :gate, keyword_init: true)

  TITULO = ::Autonomia::Guide::FluxosLigados::CABECALHO
  GATE = '- gate:'.freeze
  # As falas só servem para a busca achar.
  SO_DA_BUSCA = ['- intent:', ::Autonomia::Guide::ManualGravado::PEDIDOS].freeze

  def initialize(account:, account_user:)
    @account = account
    @account_user = account_user
  end

  # A lista para o modelo. O número é o lugar no manual: não muda com a conta nem com quem pergunta.
  def bloco
    dela, de_outros = todas.partition { |explicacao| ao_alcance?(explicacao) }
    ['[TODAS AS EXPLICAÇÕES DA PLATAFORMA, por número e título. `abrir_explicacao` traz o texto de cada uma.',
     grupo('Quem está falando pode fazer:', dela),
     grupo('Quem administra a conta faz, ou quem tem a função para isso:', de_outros)].compact.join("\n").concat(']')
  end

  def achar(numero) = todas.find { |explicacao| explicacao.numero == numero.to_i }

  private

  def todas
    @todas ||= ::Autonomia::Guide::Seed.fluxos(@account).each_with_index.filter_map do |fluxo, indice|
      explicacao = montar(fluxo, indice + 1)
      explicacao if ligada?(explicacao)
    end
  end

  def montar(fluxo, numero)
    linhas = fluxo.lines(chomp: true)
    Explicacao.new(numero: numero, titulo: linhas.first.delete_prefix(TITULO).strip,
                   gate: linhas.find { |linha| linha.start_with?(GATE) }.to_s.delete_prefix(GATE),
                   texto: linhas.reject { |linha| linha.start_with?(*SO_DA_BUSCA) }.join("\n"))
  end

  def ligada?(explicacao)
    recursos = ::Autonomia::Guide::Gate.recursos(explicacao.gate)
    recursos.empty? || recursos.any? { |recurso| @account.feature_enabled?(recurso) }
  end

  # A mesma regra do botão da tela (`Telas#destino`). Sem ninguém logado (bateria), nada é de outro perfil.
  def ao_alcance?(explicacao)
    papeis = ::Autonomia::Guide::Gate.papeis(explicacao.gate)
    @account_user.nil? || papeis.empty? || papeis.intersect?(@account_user.permissions)
  end

  def grupo(titulo, explicacoes)
    return if explicacoes.empty?

    [titulo, *explicacoes.map { |explicacao| "#{explicacao.numero} #{explicacao.titulo}" }].join("\n")
  end
end
