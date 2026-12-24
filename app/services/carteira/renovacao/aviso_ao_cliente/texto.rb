# O texto do lembrete da renovação (#4143) com os dados do cliente. O texto é o do modelo da Meta, em português: o mesmo na
# conversa aberta, no modelo aprovado e nas prévias da tela. Sem o primeiro nome, "cliente".
module Carteira::Renovacao::AvisoAoCliente::Texto
  FINALIDADE = Carteira::Renovacao::AvisoAoCliente::Modelos::FINALIDADE
  SEGUROS = { 'auto' => 'seguro auto', 'residencial' => 'seguro residencial', 'vida' => 'seguro de vida',
              'empresarial' => 'seguro empresarial' }.freeze
  SEM_NOME = 'cliente'.freeze
  DATA = '%d/%m/%Y'.freeze

  module_function

  # apolices: os seguros que acabam no mesmo dia, numa mensagem só.
  def valores(contato, apolices)
    { '1' => TemplateFields::ContactResolver.first_name(contato) || SEM_NOME, '2' => corretora(contato.account),
      '3' => seguro(apolices), '4' => apolices.first.fim_vigencia.strftime(DATA) }
  end

  def preencher(momento, valores)
    Whatsapp::Templates::EnvioForaDaJanela.preencher(pronto(momento).texto, valores)
  end

  # As prévias da tela: a corretora de verdade, com um cliente e um seguro inventados.
  def exemplo(momento, account, fim)
    pronto = pronto(momento)
    preencher(momento, { '1' => Whatsapp::Templates::Finalidades.exemplo('cliente.primeiro_nome'), '2' => corretora(account),
                         '3' => pronto.exemplos.fetch('negocio.titulo'), '4' => fim.strftime(DATA) })
  end

  def seguro(apolices)
    return "pacote de #{apolices.size} seguros" if apolices.many?

    apolice = apolices.first
    "#{SEGUROS.fetch(apolice.tipo, 'seguro')} da #{apolice.seguradora.squish}"
  end

  def corretora(account)
    TemplateFields::AccountResolver.new(account).value('minha_empresa.nome').to_s.squish
  end

  def pronto(momento)
    Whatsapp::Templates::Finalidades.pronto(FINALIDADE, momento: momento)
  end
end
