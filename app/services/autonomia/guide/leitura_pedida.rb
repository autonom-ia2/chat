# O que o modelo quis ler, na forma que a plataforma entende (#4082).
#
# O catálogo diz "contacts/:id" e o modelo às vezes escreve "contacts/12", põe o filtro no endereço ou manda o id com outro
# nome. O sentido é um só, e recusar custava uma ida inteira ao modelo (4 a 5 segundos para a pessoa) até ele acertar a
# forma. Aqui só se troca a FORMA, e só quando existe uma leitura única que serve: na dúvida, a recusa diz o que existe.
#
# Não é porta nova: o que sai daqui passa pelo mesmo catálogo e pela mesma permissão de sempre.
class Autonomia::Guide::LeituraPedida
  PARAMETRO = ::Autonomia::Guide::Consulta::PARAMETRO
  MAX_PARECIDAS = 8

  attr_reader :recurso, :parametros

  def initialize(recurso, parametros, catalogo:)
    @catalogo = catalogo
    @parametros = (parametros || {}).to_h.transform_keys(&:to_s)
    @recurso = recurso.to_s.strip.delete_prefix('/')
    tirar_filtros_do_endereco
    achar_no_catalogo
    pedir_um_so
    dar_o_nome_certo_ao_id
  end

  # As leituras com alguma palavra em comum com a que não existe, as mais parecidas primeiro.
  def parecidas
    return [] if @catalogo.include?(@recurso) || ::Autonomia::Guide::Acoes.fora_do_catalogo?("GET #{@recurso}")

    palavras = palavras_de(@recurso)
    @catalogo.map { |nome| [nome, (palavras_de(nome) & palavras).size] }.reject { |_nome, comuns| comuns.zero? }
             .sort_by { |nome, comuns| [-comuns, nome.length, nome] }.first(MAX_PARECIDAS).map(&:first)
  end

  private

  # "conversations?status=open": o que está depois do "?" é filtro. O que veio no campo próprio vale mais.
  def tirar_filtros_do_endereco
    endereco, texto = @recurso.split('?', 2)
    filtros = Rack::Utils.parse_nested_query(texto)
    # Filtro composto a leitura não leva: a recusa diz isso, em vez de ler sem ele.
    return if filtros.values.flatten.any?(Hash)

    @recurso = endereco.to_s.chomp('/')
    @parametros = filtros.merge(@parametros)
  rescue ArgumentError, TypeError
    nil
  end

  # "contacts/12" e "contacts/:contact_id" são "contacts/:id", quando só uma leitura tem essa forma.
  def achar_no_catalogo
    return if @catalogo.include?(@recurso)

    pedidos = @recurso.split('/')
    servem = @catalogo.select { |nome| mesma_forma?(nome.split('/'), pedidos) }
    return unless servem.one?

    preencher(servem.first.split('/').zip(pedidos))
    @recurso = servem.first
  end

  def mesma_forma?(existentes, pedidos)
    existentes.size == pedidos.size && existentes.each_with_index.all? do |existente, posicao|
      pedido = pedidos[posicao]
      next true if existente == pedido
      next false unless parametro?(existente)

      numero?(pedido) || (parametro?(pedido) && nome_de(pedido) == outro_nome(existentes, posicao))
    end
  end

  # O id do registro tem dois nomes: "id" e o do próprio registro ("contact_id" em "contacts"). De outro registro, nunca:
  # o 3 de `inbox_id` não é o contato 3.
  def outro_nome(segmentos, posicao)
    do_registro = "#{segmentos[posicao - 1].singularize}_id"
    { 'id' => do_registro, do_registro => 'id' }[nome_de(segmentos[posicao])]
  end

  def preencher(pares)
    pares.each do |existente, pedido|
      next if existente == pedido

      valor = parametro?(pedido) ? @parametros.delete(nome_de(pedido)) : pedido
      @parametros[nome_de(existente)] = valor unless valor.nil?
    end
  end

  # "contacts" com {"id": 12}: a lista não lê `id`, e a leitura de um só existe.
  def pedir_um_so
    um_so = "#{@recurso}/#{PARAMETRO}id"
    return if @parametros['id'].blank? || dos_parametros.any?
    return unless @catalogo.include?(@recurso) && @catalogo.include?(um_so)
    return if Array(::Autonomia::Guide::Formatos.leituras.dig(@recurso, 'parametros')).include?('id')

    @recurso = um_so
  end

  # {"id": 5} em "conversations/:conversation_id/messages", ou {"contact_id": 5} em "contacts/:id".
  def dar_o_nome_certo_ao_id
    return unless dos_parametros.one?

    segmentos = @recurso.split('/')
    falta = dos_parametros.first
    outro = outro_nome(segmentos, segmentos.index("#{PARAMETRO}#{falta}"))
    @parametros[falta] = @parametros.delete(outro) if @parametros[falta].blank? && @parametros[outro].present?
  end

  def dos_parametros = @recurso.split('/').select { |segmento| parametro?(segmento) }.map { |segmento| nome_de(segmento) }

  def palavras_de(nome) = nome.split('/').reject { |parte| parametro?(parte) || numero?(parte) }.map(&:singularize)

  def parametro?(segmento) = segmento.start_with?(PARAMETRO)

  def nome_de(segmento) = segmento.delete_prefix(PARAMETRO)

  def numero?(segmento) = segmento.to_i.positive? && segmento.to_i.to_s == segmento
end
