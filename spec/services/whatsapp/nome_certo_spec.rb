require 'rails_helper'

# #4260 — troca sozinho quando é seguro; na dúvida o nome fica, com o do WhatsApp sugerido.
describe Whatsapp::NomeCerto do
  let(:contact) { create(:contact, name: 'Loja do Tonho', phone_number: '+5511900000001') }

  def leitura(agenda: nil, perfil: nil, origem: :equipe)
    Waha::NomeNaAgenda::Leitura.new(agenda, perfil, agenda && origem)
  end

  # [o nome que ficou, o que a tela sugere]
  def resultado(lida, outras: [], **)
    regra = described_class.new(contact, leitura: lida, outras: -> { outras }, **)
    regra.aplicar
    [contact.reload.name, regra.sugestao]
  end

  describe 'nome da agenda do celular' do
    it 'sem conflito, entra sozinho uma única vez e guarda o anterior' do
      expect(resultado(leitura(agenda: 'Marina Duarte', perfil: 'Mari'))).to eq(['Marina Duarte', nil])
      expect(Whatsapp::NomeTrocado.a_desfazer(contact)).to eq('Loja do Tonho')

      expect(resultado(leitura(agenda: 'Marina Lima', perfil: 'Mari'))).to eq(['Marina Duarte', 'Marina Lima'])
    end

    it 'com outro celular dizendo outro nome, ou sem resposta, fica com a sugestão' do
      [leitura(agenda: 'Tonho'), leitura(agenda: 'Loja do Tonho'), leitura(agenda: 'Tonho', origem: :duvida), nil].each do |outra|
        expect(resultado(leitura(agenda: 'Marina Duarte'), outras: [outra])).to eq(['Loja do Tonho', 'Marina Duarte'])
      end
    end

    it 'o nome que nós gravamos em outro celular não é conflito' do
      outras = [leitura(agenda: 'Loja do Tonho', origem: :nosso), leitura]

      expect(resultado(leitura(agenda: 'Marina Duarte'), outras: outras).first).to eq('Marina Duarte')
    end

    it 'com número, ou com a marca antiga, só sugere' do
      expect(resultado(leitura(agenda: 'Marina 1042'))).to eq(['Loja do Tonho', 'Marina 1042'])
      expect(resultado(leitura(agenda: 'Marina', origem: :duvida))).to eq(['Loja do Tonho', 'Marina'])
    end

    it 'igual ao painel: nada aparece, nem o nome do perfil, e o perfil não completa o nome' do
      contact.update!(name: 'Marina')

      expect(resultado(leitura(agenda: 'Marina', perfil: 'Marina Duarte'))).to eq(['Marina', nil])
      expect(resultado(leitura(agenda: 'Marina', perfil: 'Outra Pessoa'))).to eq(['Marina', nil])
    end

    it 'menos completo que o painel: fica, sem sugestão' do
      expect(resultado(leitura(agenda: 'Tonho', perfil: 'Marina'))).to eq(['Loja do Tonho', nil])
    end

    it 'que nós gravamos antes de o nome mudar não conta: vale o perfil' do
      expect(resultado(leitura(agenda: 'Marina', perfil: 'Ana', origem: :nosso))).to eq(['Loja do Tonho', 'Ana'])
    end

    it 'o número mudou de dono: o nome anterior, ainda na agenda, não volta' do
      contact.update!(additional_attributes: { Whatsapp::PerfilDoContato::NOME => 'Loja do Tonho' })

      expect(resultado(leitura(agenda: 'Loja do Tonho', perfil: 'Ana Souza'))).to eq(['Ana Souza', nil])
      expect(resultado(leitura(agenda: 'Loja do Tonho', perfil: 'Ana Souza'))).to eq(['Ana Souza', nil])
    end

    it 'nome escrito por pessoa enquanto os celulares respondiam não é trocado' do
      outras = lambda do
        Contact.find(contact.id).update!(name: 'Tonho', additional_attributes: { Whatsapp::NomeTrocado::ESCRITO => {} })
        []
      end
      described_class.new(contact, leitura: leitura(agenda: 'Marina'), outras: outras).aplicar

      expect(contact.reload.name).to eq('Tonho')
    end
  end

  describe 'nome do perfil, sem nome na agenda' do
    it 'completa o painel que é só um pedaço dele' do
      contact.update!(name: 'Marina')

      expect(resultado(leitura(perfil: 'Marina Duarte'))).to eq(['Marina Duarte', nil])
    end

    it 'diferente, é sugerido; menos completo, não' do
      expect(resultado(leitura(perfil: 'Marina'))).to eq(['Loja do Tonho', 'Marina'])
      expect(resultado(leitura(perfil: 'Tonho'))).to eq(['Loja do Tonho', nil])
    end

    it 'sem celular, vale o último perfil registrado; com o celular sem resposta, ele só é sugerido' do
      contact.update!(name: 'Marina', additional_attributes: { Whatsapp::PerfilDoContato::NOME => 'Marina Duarte' })

      expect(resultado(nil, sem_resposta: true)).to eq(['Marina', 'Marina Duarte'])
      expect(resultado(nil)).to eq(['Marina Duarte', nil])
    end

    it 'telefone no lugar do nome não é sugerido' do
      contact.update!(additional_attributes: { Whatsapp::PerfilDoContato::NOME => '+5511900000001' })

      expect(resultado(nil)).to eq(['Loja do Tonho', nil])
    end
  end

  it 'nome escrito no painel: nunca muda, e só volta a sugerir se o do WhatsApp mudar' do
    contact.update!(additional_attributes: { Whatsapp::PerfilDoContato::NOME => 'Marina',
                                             Whatsapp::NomeTrocado::ESCRITO => { 'perfil' => 'Marina' } })

    expect(resultado(leitura(agenda: 'Marina Duarte', perfil: 'Marina'))).to eq(['Loja do Tonho', nil])
    expect(resultado(leitura(agenda: 'Marina Duarte', perfil: 'Ana'))).to eq(['Loja do Tonho', 'Ana'])
  end
end
