# #4260 — o que fica guardado no contato quando o nome dele muda, em `additional_attributes`:
#
# - TROCADO: a última troca que o chat2you fez sozinho ({ nome: o anterior, novo:, origem:, em: }). É o que o "Desfazer" do
#   painel devolve, por PRAZO, enquanto o nome ainda for o que a troca pôs.
# - ESCRITO: uma pessoa escreveu o nome no painel. Esse nome nunca mais é trocado sozinho. Guarda o perfil do WhatsApp
#   daquele momento, para o painel voltar a sugerir só se o nome no WhatsApp mudar.
# - AGENDA_USADA: o nome da agenda do celular não entra mais sozinho: já entrou (acontece uma única vez por contato) ou a
#   pessoa escolheu o do perfil.
module Whatsapp::NomeTrocado
  TROCADO = 'nome_trocado_sozinho'.freeze
  ESCRITO = 'nome_escrito_no_painel'.freeze
  AGENDA_USADA = 'nome_da_agenda_usado'.freeze
  PRAZO = 7.days

  module_function

  def escrito?(contato)
    contato.additional_attributes.to_h.key?(ESCRITO)
  end

  # O registro da troca, para gravar junto com o nome. Nome automático (telefone, código) não volta: não há o que desfazer.
  def registro(contato, novo, origem)
    return {} if Waha::NomeAutomatico.automatico?(contato.name, contato)

    { TROCADO => { 'nome' => contato.name, 'novo' => novo, 'origem' => origem.to_s, 'em' => Time.current.iso8601 } }
  end

  def nome_anterior(contato)
    contato.additional_attributes.to_h[TROCADO].to_h['nome']
  end

  # O nome que o "Desfazer" devolve agora, ou nil.
  def a_desfazer(contato)
    troca = contato.additional_attributes.to_h[TROCADO].to_h
    return unless troca['nome'].present? && troca['novo'] == contato.name

    troca['nome'] if Time.zone.parse(troca['em'].to_s)&.after?(PRAZO.ago)
  end

  # Quem desfaz escolheu o nome antigo: ele conta como escrito por pessoa e não é mais trocado.
  def desfazer(contato)
    contato.with_lock do
      anterior = a_desfazer(contato)
      escrever(contato, anterior) if anterior
    end
  end

  # "Usar este nome". O do perfil continua acompanhando o WhatsApp (#3677), e a agenda não entra mais sozinha por cima da
  # escolha; o da agenda foi escolha da pessoa e fica.
  def usar(contato, nome)
    contato.with_lock do
      next escrever(contato, nome) unless nome == contato.additional_attributes.to_h[Whatsapp::PerfilDoContato::NOME]

      atributos = contato.additional_attributes.to_h.except(ESCRITO, TROCADO).merge(AGENDA_USADA => true)
      contato.update!(name: nome, additional_attributes: atributos)
    end
  end

  def escrever(contato, nome)
    atributos = contato.additional_attributes.to_h.except(TROCADO).merge(marca_de_escrito(contato))
    contato.update!(name: nome, additional_attributes: atributos)
  end

  def marca_de_escrito(contato)
    { ESCRITO => { 'perfil' => contato.additional_attributes.to_h[Whatsapp::PerfilDoContato::NOME] } }
  end
end
