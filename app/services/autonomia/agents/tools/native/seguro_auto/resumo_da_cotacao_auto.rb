# O QUE O MODELO LÊ DE UMA COTAÇÃO do Seguro Auto Justos (#3273, T12; "Retorno ao modelo" dos contratos comuns do PR2):
# o carro (marca e modelo, ano), os planos com preço anual, à vista e parcelado (sempre do pricing, R2), as coberturas
# em rótulo, os ajustes do personalizado, a chave do plano gravado (o do PDF), se o PDF vai junto nesta resposta, se é
# renovação e se o preço já tem o condutor jovem (R-J7). Com o personalizado recusado pela Justos no preço, o aviso
# `personalizado` (T12 correção 1).
#
# NUNCA dado pessoal (CPF, placa, chassi, nome, nascimento, sexo, e-mail, telefone) nem comissão (R4, R5): só lê o
# carro sem placa (`veiculo`), as condições, os planos e o `gravado`, que não os guardam.
#
# A cobertura que está na seleção (e no preço) mas não tem rótulo (peril novo da Justos, slug fora das tabelas) sumiria
# da lista e o agente diria que o plano não a tem: é rastreada no log com o peril e o slug (contrato T9, R-P9; não é
# recusa).
module Autonomia::Agents::Tools::Native::SeguroAuto::ResumoDaCotacaoAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  AVISO_RENOVACAO = 'cotado como seguro novo; com a apólice entra o bônus'.freeze
  # T12 correção 1: a Justos recusou o preço do personalizado; os prontos seguem.
  AVISO_PERSONALIZADO = 'essa combinação de coberturas não existe para este carro; os planos prontos estão abaixo e o PDF ' \
                        'é de um deles. Diga isso ao cliente e ofereça o plano pronto mais perto do que ele pediu.'.freeze

  module_function

  # -> o JSON ao modelo. `ja_enviado`: a mesma cotação já foi entregue antes com o PDF (repetição, R6);
  # `aviso_renovacao`: o cliente tem seguro e não deu a apólice; `extra`: os avisos da resposta da cotação
  # (`proposta_do_carro` = `{ situacao, instrucao }`, quando a proposta deste carro impediu o PUT, T14 correção 3;
  # `aviso_plano`, quando o plano pedido pelo nome não veio nesta cotação), só os presentes.
  def json(cotacao, pdf_vai_junto:, ja_enviado: false, aviso_renovacao: false, extra: {})
    rastrear_sem_rotulo(cotacao)
    resumo = { veiculo: veiculo(cotacao.veiculo.to_h), planos: SeguroAuto::PlanosDoAuto.resumo(cotacao.planos, cotacao.opcoes),
               ajustes: ajustes(cotacao), plano_do_pdf: cotacao.gravado.to_h['chave'], pdf_vai_junto: pdf_vai_junto,
               renovacao: cotacao.renovacao?, condutor_jovem_no_preco: cotacao.condicoes.to_h['under_24'] == true }
    resumo[:ja_enviado] = true if ja_enviado
    resumo[:aviso_renovacao] = AVISO_RENOVACAO if aviso_renovacao
    resumo.merge!(extra.compact)
    resumo[:personalizado] = AVISO_PERSONALIZADO if cotacao.condicoes.to_h['personalizado_recusado'] == true
    JSON.generate(resumo)
  end

  # A descrição da versão FIPE já começa pela marca ("Nissan - MARCH S 1.6"); senão, a marca vai na frente.
  def veiculo(dados)
    modelo = dados['modelo'].to_s
    marca = dados['marca'].to_s
    nome = marca.empty? || modelo.start_with?(marca) ? modelo : "#{marca} #{modelo}"
    { marca_modelo: nome.strip, ano_modelo: dados['ano_modelo'] }
  end

  def ajustes(cotacao)
    Array(cotacao.plano(SeguroAuto::PlanosDoAuto::PERSONALIZADO)&.dig('ajustes'))
  end

  def rastrear_sem_rotulo(cotacao)
    cotacao.planos.each { |plano| rastrear_plano(cotacao, plano) }
  end

  # Um plano só (a simulação e a escolha do plano, T13, devolvem um plano).
  def rastrear_plano(cotacao, plano)
    SeguroAuto::RotulosDoAuto.sem_rotulo(plano['selecao'], cotacao.opcoes).each do |item|
      Rails.logger.warn("[autonomia][seguro_auto] cobertura_sem_rotulo cotacao=#{cotacao.id} plano=#{plano['chave']} " \
                        "peril=#{item['peril']} slug=#{item['slug']}")
    end
  end
end
