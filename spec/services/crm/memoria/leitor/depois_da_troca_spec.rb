require 'rails_helper'

# #4161: a memória que o agente lê acompanha a troca de número da ficha. Os dados são fictícios.
RSpec.describe Crm::Memoria::Leitor::DepoisDaTroca, :aggregate_failures do
  include_context 'with crm responsible agent'

  let(:inbox) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 'corretora' }).inbox }
  let(:card) { create_card(pipeline: suporte) }

  before do
    ligar_memoria!(account)
    conversation.reload
  end

  # Sem mensagem de apoio, o banco só aceita o fato do sistema, da ferramenta ou da pessoa.
  def fato!(chave, provas)
    fonte = provas.empty? ? 'sistema' : 'cliente'
    Crm::Memoria::Gravador.gravar!(account_id: account.id, contact_id: contact.id, escopo: 'card', card_id: card.id, tipo: 'fato', chave: chave,
                                   valor: "valor de #{chave}", fonte: fonte, status: 'alegado', prova_message_ids: provas, gerado_por: 'teste')
  end

  def disse = mensagem!(conversation, content: 'oi').id
  def consultou! = Carteira::Confirmacao.mostrou?(conversation.contact_inbox, account)

  def trocou_de_numero!
    travel 1.minute
    contact.reload.update!(additional_attributes: { Carteira::NumeroDaConversa::TROCOU_EM => Time.current.to_f })
    travel 1.minute
  end

  def lidos
    leitura = Crm::Memoria::Leitor.para(finalidade: :responder, account: account, conversation: conversation.reload)
    leitura.agora_fatos.map(&:chave)
  end

  it 'sai o que se apoia em mensagem de antes, mesmo registrado depois, e fica o de agora' do
    antiga = disse
    fato!('de_antes', [antiga])
    fato!('sem_prova', [])
    consultou!
    trocou_de_numero!
    fato!('registrado_tarde', [antiga])
    fato!('apoio_misto', [antiga, disse])
    fato!('de_agora', [disse])

    expect(lidos).to eq(['de_agora'])
    expect(Crm::MemoriaFato.vivos.where(contact_id: contact.id).pluck(:chave)).to include('de_antes', 'sem_prova', 'registrado_tarde')
  end

  it 'sem consulta antes, ou sem a troca, a memória é a mesma, na mesma ordem' do
    fato!('primeiro', [disse])
    fato!('segundo', [])
    inteira = lidos
    expect(inteira).to contain_exactly('primeiro', 'segundo')

    consultou!
    expect(lidos).to eq(inteira)

    Carteira::Confirmacao.delete_all
    trocou_de_numero!
    expect(lidos).to eq(inteira)
  end
end
