# O QUE O AGENTE JÁ DISSE DESTE CASO (#3991, PR 3): o modelo só vê a foto no turno em que ela chega (o histórico é só texto). Na
# chamada seguinte, o número da apólice que ele leu na foto já não está com ele, e a nota saía sem ele (teste com IA, 18/12/2026).
# Aqui cada chamada soma às anteriores da mesma conversa e do mesmo caso: as listas juntam o que veio, sem repetir; num campo de um
# valor só, o valor novo não vazio vence, e a parte ou o valor trocado fica em `ditos_antes` para a nota (#3998). Cifrado, como a
# leitura do edital: a descrição de uma foto pode trazer dado pessoal.
#
# Cache fora do ar: o `redis_cache_store` devolve nil na leitura e false na escrita, sem levantar, e o caso segue com o que veio na
# chamada.
module Autonomia::Agents::Tools::Native::SeguroGarantia::CasoGuardado
  Guardado = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Guardado

  # Sete dias: o cliente que manda a apólice dias depois, quando acha, ainda cai no mesmo caso; depois disso é outro pedido.
  PRAZO = 7.days
  LISTAS = %w[documentos_vistos numeros nao_tem coberturas_exigidas].freeze
  # Vale só para a chamada em que veio.
  DESTA_CHAMADA = %w[entregar_agora].freeze
  # As partes e o valor não somem quando o cliente diz outro (#3998): o novo vale, e o anterior vai à nota como "dito antes", para a
  # equipe ver a troca. A parte vai como o par [nome, CNPJ] de antes (o CNPJ só quando foi ele que mudou), para o nome antigo não se
  # separar do CNPJ dele.
  PARTES = { 'empresa' => %w[empresa cnpj_da_empresa], 'quem_pede' => %w[quem_pede cnpj_de_quem_pede] }.freeze
  # Só daqui: o que vier com este nome do modelo é ignorado.
  DITOS_ANTES = 'ditos_antes'.freeze

  module_function

  # -> os dados desta chamada somados aos das anteriores.
  def juntar(conversa, dados)
    agora = dados.except(*DESTA_CHAMADA, DITOS_ANTES)
    juntos = somar(Guardado.abrir(Rails.cache.read(chave(conversa, dados['caso']))).to_h, agora)
    Rails.cache.write(chave(conversa, dados['caso']), Guardado.cifrar(juntos), expires_in: PRAZO)
    juntos.merge(dados.slice(*DESTA_CHAMADA))
  end

  def somar(antes, agora)
    juntos = antes.merge(agora) do |campo, anterior, novo|
      LISTAS.include?(campo) ? (Array(anterior) + Array(novo)).uniq : (novo.presence || anterior)
    end
    trocados = trocas(antes, agora)
    return juntos if trocados.empty?

    juntos.merge(DITOS_ANTES => antes[DITOS_ANTES].to_h.merge(trocados) { |_, velhos, novos| (Array(velhos) + novos).uniq })
  end

  # { 'empresa' => [[nome, cnpj]], 'valor' => [valor] }: o que esta chamada trocou, como era antes.
  def trocas(antes, agora)
    partes = PARTES.filter_map do |parte, (nome, cnpj)|
      cnpj_mudou = trocou?(cnpj, antes[cnpj], agora[cnpj])
      [parte, [[antes[nome], (antes[cnpj] if cnpj_mudou)]]] if cnpj_mudou || trocou?(nome, antes[nome], agora[nome])
    end
    partes.to_h.merge(trocou?('valor', antes['valor'], agora['valor']) ? { 'valor' => [antes['valor']] } : {})
  end

  # O mesmo dado escrito de outro jeito (o CNPJ com ou sem pontos, 12500 e 12500.0) não é troca.
  def trocou?(campo, anterior, novo)
    anterior.present? && novo.present? && forma(campo, anterior) != forma(campo, novo)
  end

  def forma(campo, valor)
    return valor.to_s.delete('^0-9A-Za-z').upcase if campo.start_with?('cnpj')
    return BigDecimal(valor.to_s, exception: false) || valor.to_s.squish if campo == 'valor'

    valor.to_s.squish.downcase
  end

  def chave(conversa, caso)
    "autonomia:garantia:caso:v1:#{conversa.account_id}:#{conversa.id}:#{caso}"
  end
end
