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
  def fato!(chave, provas, **outros)
    fonte = provas.empty? ? 'sistema' : 'cliente'
    Crm::Memoria::Gravador.gravar!(account_id: account.id, contact_id: contact.id, escopo: 'card', card_id: card.id, tipo: 'fato', chave: chave,
                                   valor: "valor de #{chave}", fonte: fonte, status: 'alegado', prova_message_ids: provas, gerado_por: 'teste',
                                   **outros)
  end

  def disse(texto = 'oi') = mensagem!(conversation, content: texto).id
  def consultou! = Carteira::Confirmacao.mostrou?(conversation.contact_inbox, account)

  def trocou_de_numero!
    travel 1.minute
    contact.reload.update!(additional_attributes: { Carteira::NumeroDaConversa::TROCOU_EM => Time.current.to_f })
    travel 1.minute
  end

  def ler = Crm::Memoria::Leitor.para(finalidade: :responder, account: account, conversation: conversation.reload)
  def lidos = ler.agora_fatos.map(&:chave)
  def falta = ler.agora_do_sistema.find { |linha| linha.chave == 'falta' }&.valor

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

  it 'o pedido encerrado depois da troca não traz o item de um card de antes; o de um card de agora entra' do
    consultou!
    antigo = card
    trocou_de_numero!
    novo = create_card(pipeline: comercial)
    [antigo, novo].each { |pedido| Crm::Memoria::Fechamento.gravar!(pedido, 'ganho', Time.current) }

    encerrados = ler.antes.select { |linha| linha.chave == Crm::Memoria::Catalogo::PEDIDO_ENCERRADO }
    expect(encerrados.map(&:id)).to eq([Crm::MemoriaFato.find_by!(item_ref: "card:#{novo.id}").id])
  end

  it 'o que só foi dito antes da troca volta a faltar no pedido' do
    CustomAttributeDefinition.create!(account: account, attribute_key: 'cep', attribute_display_name: 'CEP',
                                      attribute_display_type: :text, attribute_model: :card_attribute)
    Crm::Memoria::Catalogo.sincronizar!(account)
    Crm::MemoriaChave.find_by!(account: account, chave: 'cep').update!(obrigatoria: true)
    fato!('cep', [disse])
    consultou!
    expect(falta).to be_nil

    trocou_de_numero!
    expect(falta).to eq('CEP')
  end

  it 'o mesmo dado dito de novo depois da troca volta a ser lido, uma vez só, e o que a equipe confirmou continua confirmado' do
    antiga = disse
    %w[cep placa].each { |chave| fato!(chave, [antiga]) }
    Crm::MemoriaFato.find_by!(chave: 'placa').update!(fonte: 'pessoa_corrigiu', status: 'confirmado', travado: true)
    consultou!
    trocou_de_numero!
    %w[cep placa].each { |chave| fato!(chave, [antiga, disse]) }
    expect(lidos).to be_empty
    expect(Crm::MemoriaFato.where(contact_id: contact.id).pluck(:versao)).to eq([1, 1])

    # A avaliação cita a mensagem de antes junto com a de agora.
    ditas = %w[cep placa].index_with { |chave| disse("é valor de #{chave}") }
    2.times { ditas.each { |chave, dita| fato!(chave, [antiga, dita]) } }
    expect(lidos).to contain_exactly('cep', 'placa')
    vigentes = Crm::MemoriaFato.vigentes.where(contact_id: contact.id).index_by(&:chave)
    expect(vigentes.transform_values(&:versao)).to eq('cep' => 2, 'placa' => 2)
    expect(vigentes.transform_values(&:prova_message_ids)).to eq(ditas.transform_values { |dita| [dita] })
    expect(vigentes['placa']).to have_attributes(fonte: 'pessoa_corrigiu', status: 'confirmado', travado: true)
  end

  it 'o mesmo valor, sem o item de antes escrito agora, continua fora: a placa era de outra pessoa' do
    antiga = disse('valor de modelo, placa ABC1D23')
    fato!('modelo', [antiga], item_ref: 'ABC1D23')
    consultou!
    trocou_de_numero!
    fato!('modelo', [antiga, disse('valor de modelo')], item_ref: 'ABC1D23')
    expect(lidos).to be_empty

    dele = disse('valor de modelo')
    fato!('modelo', [antiga, dele, disse('a placa é ABC1D23')], item_ref: 'ABC1D23')
    expect(lidos).to eq(['modelo'])
    expect(Crm::MemoriaFato.vigentes.find_by!(contact_id: contact.id, chave: 'modelo').prova_message_ids).to eq([dele])
  end

  it 'a correção da equipe volta a ser lida e continua valendo se o cliente apagar a mensagem' do
    Crm::Memoria::Correcao.corrigir!(card: card, user: create(:user, account: account), grupo: 'pedido', chave: 'placa', valor: 'valor de placa')
    consultou!
    trocou_de_numero!
    expect(lidos).to be_empty

    dita = disse('valor de placa')
    fato!('placa', [dita])
    expect(lidos).to eq(['placa'])
    Crm::Memoria::Recalcular.mensagem_apagada!(Message.find(dita))
    expect(lidos).to eq(['placa'])
    expect(Crm::MemoriaFato.vigentes.find_by!(contact_id: contact.id, chave: 'placa')).to have_attributes(fonte: 'pessoa_corrigiu', travado: true)
  end

  it 'sem a troca, o mesmo dado dito de novo não ganha outra versão' do
    consultou!
    2.times { fato!('cep', [disse]) }

    expect(Crm::MemoriaFato.where(contact_id: contact.id).sole.versao).to eq(1)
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
