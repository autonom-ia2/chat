require 'rails_helper'

# #3677 — nome e foto do contato acompanham o perfil do WhatsApp; nome escrito por pessoa, nunca.
describe Whatsapp::PerfilDoContato do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account, name: 'Carlos', phone_number: '+5511900000001') }

  def registro
    contact.reload.additional_attributes[described_class::NOME]
  end

  def com_registro(nome)
    contact.update!(additional_attributes: { 'city' => 'Campinas', described_class::NOME => nome })
  end

  describe '.acompanhar_nome' do
    it 'o nome que veio do WhatsApp troca quando o perfil muda, sem perder os outros atributos' do
      com_registro('Carlos')

      described_class.acompanhar_nome(contact, '  Ana   Souza ')

      expect(contact.reload.name).to eq('Ana Souza')
      expect(contact.additional_attributes).to include('city' => 'Campinas', described_class::NOME => 'Ana Souza')
    end

    it 'nome escrito por pessoa (diferente do último perfil) fica, e o perfil novo é registrado' do
      com_registro('Carlinhos')

      described_class.acompanhar_nome(contact, 'Ana')

      expect(contact.reload.name).to eq('Carlos')
      expect(registro).to eq('Ana')
    end

    it 'contato antigo sem registro: nome igual ao perfil conta como do WhatsApp e passa a acompanhar' do
      described_class.acompanhar_nome(contact, 'Carlos')
      expect([contact.reload.name, registro]).to eq(%w[Carlos Carlos])

      described_class.acompanhar_nome(contact, 'Ana')

      expect(contact.reload.name).to eq('Ana')
    end

    it 'contato antigo sem registro e nome diferente do perfil: não há como saber quem escreveu, o nome fica' do
      described_class.acompanhar_nome(contact, 'Ana')
      described_class.acompanhar_nome(contact, 'Beatriz')

      expect(contact.reload.name).to eq('Carlos')
      expect(registro).to eq('Beatriz')
    end

    it 'guarda o nome anterior de toda troca, para desfazer (#4260)' do
      com_registro('Carlos')

      described_class.acompanhar_nome(contact, 'Ana')

      expect(Whatsapp::NomeTrocado.a_desfazer(contact)).to eq('Carlos')
    end

    it 'nome escrito no painel fica, mesmo igual ao perfil registrado (#4260)' do
      contact.update!(additional_attributes: { described_class::NOME => 'Carlos', Whatsapp::NomeTrocado::ESCRITO => { 'perfil' => 'Carlos' } })

      described_class.acompanhar_nome(contact, 'Carlos Souza', completar: true)

      expect(contact.reload.name).to eq('Carlos')
      expect(registro).to eq('Carlos Souza')
    end

    it 'com `completar`, o pedaço do perfil e o nome sem acento dão lugar a ele; com número ou sem `completar`, não (#4260)' do
      com_registro('Outro')
      described_class.acompanhar_nome(contact, 'Carlos Souza')
      described_class.acompanhar_nome(contact, 'Carlos 1234', completar: true)
      expect(contact.reload.name).to eq('Carlos')

      described_class.acompanhar_nome(contact, 'Carlos José', completar: true)
      expect(contact.reload.name).to eq('Carlos José')
      contact.update!(name: 'carlos jose', additional_attributes: { described_class::NOME => 'Outro' })
      described_class.acompanhar_nome(contact, 'Carlos José', completar: true)
      expect(contact.reload.name).to eq('Carlos José')
    end

    it 'nome automático (telefone) dá lugar ao perfil' do
      contact.update!(name: '+55 11 90000-0001')

      described_class.acompanhar_nome(contact, 'Ana')

      expect(contact.reload.name).to eq('Ana')
    end

    it 'quem chama pode dizer que o nome é automático' do
      described_class.acompanhar_nome(contact, 'Ana', automatico: -> { true })

      expect(contact.reload.name).to eq('Ana')
    end

    it 'o nome automático de quem chama é conferido de novo com o contato travado' do
      contact.update!(name: '+1 202-555-0100')
      Contact.find(contact.id).update!(name: 'Dona Maria')

      described_class.acompanhar_nome(contact, 'Ana', automatico: -> { contact.name == '+1 202-555-0100' })

      expect(contact.reload.name).to eq('Dona Maria')
    end

    it 'perfil vazio ou que é o próprio telefone não muda nada' do
      com_registro('Carlos')

      ['', '  ', '+5511900000001'].each { |perfil| described_class.acompanhar_nome(contact, perfil) }

      expect([contact.reload.name, registro]).to eq(%w[Carlos Carlos])
    end

    it 'sem mudança, nem trava nem grava' do
      com_registro('Carlos')
      allow(contact).to receive(:with_lock)

      expect { described_class.acompanhar_nome(contact, 'Carlos') }.not_to(change { contact.reload.updated_at })
      expect(contact).not_to have_received(:with_lock)
    end

    it 'só o registro novo não dispara o contato atualizado' do
      com_registro('Carlinhos')

      expect { described_class.acompanhar_nome(contact, 'Ana') }.not_to(change { contact.reload.updated_at })
    end

    it 'nome escrito por pessoa enquanto a mensagem chegava fica (conferido com o contato travado)' do
      com_registro('Carlos')
      contact.reload
      Contact.find(contact.id).update!(name: 'Seu Carlos')

      described_class.acompanhar_nome(contact, 'Ana')

      expect(contact.reload.name).to eq('Seu Carlos')
      expect(registro).to eq('Ana')
    end

    it 'contato com outro campo inválido fica com o nome que tinha, sem erro' do
      com_registro('Carlos')
      contact.update_column(:email, 'invalido') # rubocop:disable Rails/SkipsModelValidations

      expect { described_class.acompanhar_nome(contact, 'Ana') }.not_to raise_error
      expect(contact.reload.name).to eq('Carlos')
    end
  end

  describe '.gravar' do
    it 'grava o nome decidido e registra o perfil' do
      contact.update!(name: '+55 11 90000-0001')

      described_class.gravar(contact, nome: 'Maria da Agenda', perfil: 'Mari')

      expect([contact.reload.name, registro]).to eq(['Maria da Agenda', 'Mari'])
    end

    it 'sem perfil, só o nome' do
      contact.update!(name: '+55 11 90000-0001')

      described_class.gravar(contact, nome: 'Maria da Agenda', perfil: nil)

      expect([contact.reload.name, registro]).to eq(['Maria da Agenda', nil])
    end
  end

  describe 'foto' do
    let(:url) { 'https://pps.whatsapp.net/v/t61/123_n.jpg?oh=a&oe=1' }

    def anexar_foto
      contact.avatar.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
    end

    it 'a mesma foto, com outros parâmetros de validade, é a mesma' do
      anexar_foto
      described_class.registrar_foto(contact, url)

      expect(described_class.mesma_foto?(contact.reload, 'https://pps.whatsapp.net/v/t61/123_n.jpg?oh=b&oe=2')).to be(true)
      expect(described_class.mesma_foto?(contact, 'https://pps.whatsapp.net/v/t61/456_n.jpg?oh=a&oe=1')).to be(false)
    end

    it 'sem foto anexada, nunca é a mesma' do
      contact.update!(additional_attributes: { described_class::FOTO => described_class.resumo(url) })

      expect(described_class.mesma_foto?(contact.reload, url)).to be(false)
    end

    it 'sem foto no WhatsApp, sai a que veio dele' do
      anexar_foto
      described_class.registrar_foto(contact, url)

      described_class.tirar_foto(contact.reload)

      expect(contact.reload.avatar).not_to be_attached
      expect(contact.additional_attributes.keys).not_to include(described_class::FOTO, described_class::ANEXO, described_class::RESUMO_DA_URL)
    end

    it 'a foto que uma pessoa subiu depois fica' do
      anexar_foto
      described_class.registrar_foto(contact, url)
      contact.reload
      anexar_foto

      described_class.tirar_foto(contact.reload)

      expect(contact.reload.avatar).to be_attached
    end

    it 'a foto que não foi anexada pela busca do WhatsApp fica' do
      anexar_foto

      described_class.tirar_foto(contact.reload)

      expect(contact.reload.avatar).to be_attached
    end
  end
end
