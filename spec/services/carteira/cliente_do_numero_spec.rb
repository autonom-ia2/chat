require 'rails_helper'

# #4030 — o cliente se confirma pelo número de onde escreve: o CPF e mais um dado. Os dados são fictícios.
RSpec.describe Carteira::ClienteDoNumero, :aggregate_failures do
  let(:account) { conta_com_carteira }
  let(:conversa) { create(:conversation, account: account) }
  let(:cpf) { '10020030088' }
  let(:cliente) { described_class.new(account, conversa.contact_inbox) }

  before do
    create(:carteira_apolice, account: account, dono_documento: cpf, segurado_nascimento: '1985-03-10', placa: 'ABC1D23')
    escreve('Meu CPF é 100.200.300-88, e o da minha esposa é 400.500.600-07')
  end

  def escreve(texto, conversation = conversa)
    create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming, content: texto)
  end

  def foto_com(lido, conversation)
    foto = escreve(nil, conversation).attachments.new(account_id: account.id, file_type: :image, meta: { 'documento_lido' => lido })
    foto.file.attach(io: StringIO.new('foto'), filename: 'cnh.jpg', content_type: 'image/jpeg')
    foto.save!
  end

  def guardada
    Carteira::Confirmacao.find_by(contact_inbox_id: conversa.contact_inbox_id)
  end

  it 'confirma com o nascimento ou com a placa, como a pessoa escreve, e o número fica reconhecido' do
    expect(cliente.documento).to be_nil
    expect(cliente.confirmar(cpf: '100.200.300-88', placa: 'abc-1d23')).to eq(:confirmado)
    expect(cliente.documento).to eq(cpf)

    outra = create(:conversation, account: account)
    escreve('10020030088', outra)
    outro = described_class.new(account, outra.contact_inbox)
    expect(outro.confirmar(cpf: cpf, nascimento: '1985-03-10')).to eq(:confirmado)
  end

  it 'o CPF que já vale para o número não pede o segundo dado de novo, e o de outra pessoa pede' do
    cliente.confirmar(cpf: cpf, placa: 'ABC1D23')

    expect(cliente.confirmar(cpf: cpf)).to eq(:confirmado)
    expect(cliente.confirmar(cpf: '40050060007')).to eq(:falta_dado)
  end

  it 'o CNPJ, o CPF errado e o dado que falta ou está fora da forma não contam como tentativa' do
    expect(cliente.confirmar(cpf: '10020030000', placa: 'ABC1D23')).to eq(:cpf_invalido)
    expect(cliente.confirmar(cpf: '11.222.333/0001-81', placa: 'ABC1D23')).to eq(:empresa)
    expect(cliente.confirmar(cpf: cpf)).to eq(:falta_dado)
    expect(cliente.confirmar(cpf: cpf, nascimento: '10 de março', placa: '12')).to eq(:dado_invalido)
    expect(guardada).to be_nil
  end

  it 'responde o mesmo para o dado errado, o CPF sem seguro e o seguro de outra conta' do
    create(:carteira_apolice, dono_documento: '40050060007', placa: 'XYZ9A87')

    expect(cliente.confirmar(cpf: cpf, placa: 'XYZ9A87')).to eq(:nao_bateu)
    expect(cliente.confirmar(cpf: '40050060007', placa: 'XYZ9A87')).to eq(:nao_bateu)
    expect(cliente.documento).to be_nil
  end

  it 'para de conferir depois de cinco erros, e volta uma hora depois do último' do
    expect(cliente.bloqueado?).to be(false)
    5.times do
      travel(14.minutes)
      expect(cliente.confirmar(cpf: cpf, placa: 'XYZ9A87')).to eq(:nao_bateu)
    end
    travel(50.minutes)
    expect(cliente.bloqueado?).to be(true)
    expect(cliente.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:muitas_tentativas)

    travel(11.minutes)
    expect(cliente.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:confirmado)
    expect(cliente.bloqueado?).to be(false)
  end

  it 'só aceita o CPF que este número escreveu, em texto ou ditado em áudio' do
    outra = create(:conversation, account: account, inbox: conversa.inbox, contact: conversa.contact)
    do_outro_numero = described_class.new(account, outra.contact_inbox)
    create(:message, account: account, inbox: outra.inbox, conversation: outra, message_type: :outgoing, content: cpf)
    expect(do_outro_numero.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:cpf_nao_escrito)

    audio = escreve(nil, outra).attachments.new(account_id: account.id, file_type: :audio, meta: { 'transcribed_text' => 'é 100 200 300 88' })
    audio.file.attach(io: StringIO.new('audio'), filename: 'audio.ogg', content_type: 'audio/ogg')
    audio.save!
    expect(described_class.new(account, outra.contact_inbox).confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:confirmado)
  end

  # #4147
  it 'na ligação, aceita o CPF que o cliente falou nela, com o outro dado certo' do
    outra = create(:conversation, account: account, inbox: conversa.inbox)
    ouvido = instance_double(Autonomia::Agents::Voz::OuvidoNaLigacao)
    allow(ouvido).to receive(:falou?).with(cpf).and_return(false, true, true)
    na_ligacao = described_class.new(account, outra.contact_inbox, ouvido: ouvido)

    expect(na_ligacao.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:cpf_nao_escrito)
    expect(na_ligacao.confirmar(cpf: cpf, placa: 'XYZ9A87')).to eq(:nao_bateu)
    expect(na_ligacao.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:confirmado)
  end

  it 'aceita o CPF da foto do documento, com o outro dado numa mensagem depois' do
    allow(Crm::Ai::Config).to receive(:media_enabled?).and_return(true)
    outra = create(:conversation, account: account, inbox: conversa.inbox)
    foto_com({ 'tipo' => 'cnh', 'campos' => [{ 'nome' => 'cpf', 'valor' => cpf, 'certeza' => 'alta' }] }, outra)

    expect(described_class.new(account, outra.contact_inbox).confirmar(cpf: cpf)).to eq(:falta_dado)
    expect(described_class.new(account, outra.contact_inbox).confirmar_com_o_que_ja_disse(nascimento: '1985-03-10')).to eq(:confirmado)
  end

  it 'só o outro dado: vale o CPF que este número já escreveu, e nunca o de quem ele não disse' do
    create(:carteira_apolice, account: account, dono_documento: '11144477735', placa: 'XYZ9A87')

    expect(cliente.confirmar_com_o_que_ja_disse(placa: 'XYZ9A87')).to eq(:nao_bateu)
    expect(guardada.erros).to eq(1)
    expect(cliente.confirmar_com_o_que_ja_disse(placa: '12')).to eq(:falta_cpf)
    expect(guardada.erros).to eq(1)
    expect(cliente.confirmar_com_o_que_ja_disse(placa: 'abc-1d23')).to eq(:confirmado)
    expect(cliente.documento).to eq(cpf)

    outra = create(:conversation, account: account)
    escreve('meu cpf: 100.200.300-88', outra)
    expect(described_class.new(account, outra.contact_inbox).confirmar_com_o_que_ja_disse(nascimento: '1985-03-10')).to eq(:confirmado)
  end

  it 'tentar datas de nascimento com o CPF de outra pessoa na conversa para em cinco, também sem repetir o CPF' do
    5.times { |n| expect(cliente.confirmar_com_o_que_ja_disse(nascimento: "1985-03-1#{n + 1}")).to eq(:nao_bateu) }

    expect(cliente.confirmar_com_o_que_ja_disse(nascimento: '1985-03-10')).to eq(:muitas_tentativas)
    expect(cliente.documento).to be_nil
  end

  it 'acertar um CPF não devolve as tentativas, e uma lista de CPFs na conversa não vale por nenhum' do
    4.times { cliente.confirmar(cpf: cpf, placa: 'XYZ9A87') }
    expect(cliente.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:confirmado)
    expect(guardada.erros).to eq(4)

    outra = create(:conversation, account: account)
    %w[10020030088 40050060007 11144477735 52998224725].each { |numero| escreve(numero, outra) }
    expect(described_class.new(account, outra.contact_inbox).confirmar_com_o_que_ja_disse(placa: 'ABC1D23')).to eq(:falta_cpf)
  end

  it 'dois CPFs desta conversa com seguro na mesma placa: ele tem de dizer qual é o dele' do
    create(:carteira_apolice, account: account, dono_documento: '40050060007', placa: 'ABC1D23')

    expect(cliente.confirmar_com_o_que_ja_disse(placa: 'ABC1D23')).to eq(:falta_cpf)
    expect(guardada).to be_nil
    expect(cliente.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:confirmado)
  end

  it 'só a placa de um carro que não é daqui: não lê foto nenhuma' do
    allow(Crm::Ai::LeitorDeDocumento).to receive(:new)

    expect(cliente.confirmar_com_o_que_ja_disse(placa: 'XYZ9A87')).to eq(:nao_bateu)
    expect(Crm::Ai::LeitorDeDocumento).not_to have_received(:new)
  end

  describe 'pela ficha' do
    let(:pessoa) { create(:contact, account: account, phone_number: '+5511987654321') }
    let(:oficial) do
      create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
    end
    let(:da_pessoa) { do_numero('551187654321') }

    def do_numero(numero)
      described_class.new(account, create(:contact_inbox, contact: pessoa, inbox: oficial, source_id: numero))
    end

    it 'o telefone da ficha, com ou sem o nono dígito, é reconhecido sem CPF, com os seguros da pessoa e os da empresa' do
      dela = create(:carteira_apolice, account: account, contact: pessoa, dono_documento: nil)
      da_empresa = create(:carteira_apolice, account: account, contact: pessoa, dono_documento: '11222333000181')

      expect(da_pessoa.seguros).to contain_exactly(dela, da_empresa)
      expect(da_pessoa.confirmar(cpf: '11.222.333/0001-81')).to eq(:confirmado)
      expect(Carteira::Confirmacao.where.not(documento: nil)).to be_empty
    end

    it 'outro número da mesma ficha, a ficha sem seguro e a que só tem os antigos não são reconhecidos' do
      vinculo = create(:contact_inbox, contact: pessoa, inbox: oficial, source_id: '551187654321')
      da_pessoa = -> { described_class.new(account, vinculo).seguros }
      expect(da_pessoa.call).to be_nil
      apolice = create(:carteira_apolice, account: account, contact: pessoa, fim_vigencia: 2.years.ago.to_date)
      expect(da_pessoa.call).to be_nil

      apolice.update!(fim_vigencia: 1.month.from_now.to_date)
      expect(da_pessoa.call).to contain_exactly(apolice)
      expect(do_numero('5511912345678').seguros).to be_nil
    end

    it 'manda o CPF mesmo assim: não volta a pedir nada, e com os dois dados certos vêm também os da outra ficha' do
      dela = create(:carteira_apolice, account: account, contact: pessoa, dono_documento: nil)
      vinculo = create(:conversation, account: account, contact: pessoa, inbox: oficial,
                                      contact_inbox: create(:contact_inbox, contact: pessoa, inbox: oficial, source_id: '5511987654321'))
      escreve(cpf, vinculo)
      quem = described_class.new(account, vinculo.contact_inbox)

      expect(quem.confirmar(cpf: cpf)).to eq(:confirmado)
      expect(quem.confirmar(cpf: cpf, placa: 'XYZ9A87')).to eq(:confirmado)
      expect(quem.seguros).to contain_exactly(dela)
      expect(quem.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:confirmado)
      expect(quem.seguros).to contain_exactly(dela, Carteira::Apolice.find_by!(dono_documento: cpf))
    end

    it 'a ficha não abre tentativas sem fim com o CPF de outra pessoa' do
      dela = create(:carteira_apolice, account: account, contact: pessoa, dono_documento: nil)
      vinculo = create(:conversation, account: account, contact: pessoa, inbox: oficial,
                                      contact_inbox: create(:contact_inbox, contact: pessoa, inbox: oficial, source_id: '5511987654321'))
      escreve(cpf, vinculo)
      quem = described_class.new(account, vinculo.contact_inbox)
      5.times { |n| quem.confirmar(cpf: cpf, nascimento: "1985-03-1#{n + 1}") }

      expect(quem.confirmar(cpf: cpf, nascimento: '1985-03-10')).to eq(:confirmado)
      expect(quem.documento).to be_nil
      expect(quem.seguros).to contain_exactly(dela)
    end

    it 'a ficha em que duas pessoas foram juntadas pede o CPF' do
      create(:carteira_apolice, account: account, contact: pessoa, dono_documento: cpf)
      outra = create(:contact, account: account)
      antiga = create(:carteira_apolice, account: account, contact: outra, dono_documento: '11144477735')
      ContactMergeAction.new(account: account, base_contact: pessoa, mergee_contact: outra).perform
      vinculo = create(:contact_inbox, contact: pessoa, inbox: oficial, source_id: '551187654321')

      expect(described_class.new(account, vinculo).seguros).to be_nil
      antiga.update!(fim_vigencia: 2.years.ago.to_date)
      expect(described_class.new(account, vinculo).seguros).to be_nil
    end

    describe 'com um seguro que chegou só pelo e-mail' do
      let(:da_lista) { create(:carteira_apolice, account: account, contact: pessoa, dono_documento: nil, placa: nil) }
      let(:vinculo) { create(:contact_inbox, contact: pessoa, inbox: oficial, source_id: '5511987654321') }

      let(:lote) { create(:carteira_leitura, account: account) }

      def quem = described_class.new(account, vinculo)

      def trazido(situacao, telefone, documento: nil)
        resultado = Carteira::Guardar::Resultado.new(apolice: da_lista, situacao: situacao)
        Carteira::SoPeloEmail.conferir(resultado, fonte: lote, telefone: telefone, documento: documento)
      end

      before { da_lista.eventos.create!(tipo: 'chegou_planilha', quando: Time.current, valores: { arquivo: 'lista.xlsx' }) }

      it 'os outros seguros da ficha seguem reconhecidos sem CPF, e só esse não aparece' do
        outro = create(:carteira_apolice, account: account, contact: pessoa, dono_documento: nil)
        trazido('nova', '+5511900000099')

        expect(da_lista.eventos.sole.valores).to eq('arquivo' => 'lista.xlsx', 'so_pelo_email' => true)
        expect(quem.seguros).to contain_exactly(outro)
        expect(quem.so_com_a_equipe?).to be(false)
      end

      it 'sozinho na ficha, a equipe responde, e trazido de novo com o telefone ou o CPF certo ele volta a aparecer' do
        [['+5511987654321', nil], [nil, '10020030088']].each do |telefone, documento|
          trazido('nova', '+5511900000099')
          expect([quem.seguros, quem.so_com_a_equipe?]).to eq([nil, true])

          trazido('igual', telefone, documento: documento)
          expect(quem.seguros).to contain_exactly(da_lista)

          Carteira::SoPeloEmail.desfazer(lote)
          expect(quem.seguros).to be_nil
        end
      end

      it 'sem telefone na lista, só esse não aparece, e trazido de novo sem telefone também não' do
        outro = create(:carteira_apolice, account: account, contact: pessoa, dono_documento: nil)
        %w[nova igual].each do |situacao|
          trazido(situacao, nil)
          expect(quem.seguros).to contain_exactly(outro)
        end
      end

      it 'chegou à ficha sem telefone: o telefone que ela ganha depois não basta' do
        pessoa.update!(phone_number: nil)
        trazido('nova', nil)
        pessoa.update!(phone_number: '+5511987654321')

        expect(quem.seguros).to be_nil
      end

      it 'com o CPF que está na ficha, aparece' do
        trazido('nova', nil)
        Relacionamentos::Documentos.new(account).guardar(pessoa, '10020030088')
        da_lista.update!(dono_documento: '40050060007')
        expect(quem.seguros).to be_nil

        da_lista.update!(dono_documento: '10020030088')
        expect(quem.seguros).to contain_exactly(da_lista)
      end
    end

    it 'a ficha que também tem um canal em que a pessoa diz quem é pede o CPF, e o WhatsApp por QR Code não é um deles' do
      apolice = create(:carteira_apolice, account: account, contact: pessoa)
      api = create(:channel_api, account: account)
      create(:contact_inbox, contact: pessoa, inbox: api.inbox)
      expect(da_pessoa.seguros).to be_nil

      api.update_columns(additional_attributes: { 'provider' => 'waha' }) # rubocop:disable Rails/SkipsModelValidations
      expect(described_class.new(account, ContactInbox.find_by!(source_id: '551187654321')).seguros).to contain_exactly(apolice)
    end

    it 'apagada a caixa do site, a ficha continua pedindo o CPF, até o telefone dela ser trocado' do
      apolice = create(:carteira_apolice, account: account, contact: pessoa)
      pessoa.update!(additional_attributes: { 'city' => 'Cidade Exemplo' })
      do_site = create(:inbox, account: account)
      create(:contact_inbox, contact: pessoa, inbox: do_site)
      numeros = %w[551187654321 5511900000077].map { |numero| create(:contact_inbox, contact: pessoa, inbox: oficial, source_id: numero) }
      seguros = ->(vinculo) { described_class.new(account, ContactInbox.find(vinculo.id)).seguros }

      DeleteObjectJob.perform_now(do_site)
      expect(pessoa.reload.additional_attributes).to include('city' => 'Cidade Exemplo')
      expect(pessoa.inboxes).to all(have_attributes(id: oficial.id))
      expect(seguros.call(numeros.first)).to be_nil

      pessoa.update!(phone_number: '+5511900000077')
      expect(seguros.call(numeros.last)).to contain_exactly(apolice)
    end

    it 'quem se identifica enquanto a caixa é apagada também pede o CPF, e a junção de fichas guarda os telefones das duas' do
      create(:carteira_apolice, account: account, contact: pessoa)
      do_site = create(:inbox, account: account)
      create(:contact_inbox, contact: pessoa, inbox: do_site)
      do_site.destroy!
      expect(da_pessoa.seguros).to be_nil

      fica = create(:contact, account: account, phone_number: nil,
                              additional_attributes: { Carteira::TelefoneDeclarado::CHAVE => { '+5511900000077' => true } })
      ContactMergeAction.new(account: account, base_contact: fica, mergee_contact: pessoa.reload).perform
      expect(fica.reload.phone_number).to eq('+5511987654321')
      expect(described_class.new(account, ContactInbox.find_by!(source_id: '551187654321')).seguros).to be_nil
    end

    it 'quem carregou a ficha antes de a caixa sair e grava depois não apaga a marca' do
      create(:carteira_apolice, account: account, contact: pessoa)
      create(:contact_inbox, contact: pessoa, inbox: create(:inbox, account: account)).destroy!

      pessoa.update!(additional_attributes: { 'social_profiles' => { 'whatsapp' => 'exemplo' } })

      expect(pessoa.reload.additional_attributes).to include('social_profiles' => { 'whatsapp' => 'exemplo' },
                                                             Carteira::TelefoneDeclarado::CHAVE => { '+5511987654321' => true })
      expect(da_pessoa.seguros).to be_nil
    end

    it 'o que vier no lugar da marca não fica na ficha nem atrapalha a marca' do
      create(:carteira_apolice, account: account, contact: pessoa)
      do_site = create(:contact_inbox, contact: pessoa, inbox: create(:inbox, account: account))
      ['texto', ['texto'], nil].each do |valor|
        pessoa.update!(additional_attributes: { 'city' => 'Exemplo', Carteira::TelefoneDeclarado::CHAVE => valor })
        expect(pessoa.reload.additional_attributes).to eq('city' => 'Exemplo')
      end

      pessoa.update_columns(additional_attributes: { Carteira::TelefoneDeclarado::CHAVE => 'texto' }) # rubocop:disable Rails/SkipsModelValidations
      do_site.destroy!

      expect(pessoa.reload.additional_attributes).to eq(Carteira::TelefoneDeclarado::CHAVE => { '+5511987654321' => true })
      expect(da_pessoa.seguros).to be_nil
    end

    it 'apagada a caixa do WhatsApp, nada muda, e a ficha que não tinha telefone não fica marcada' do
      apolice = create(:carteira_apolice, account: account, contact: pessoa)
      outra_caixa = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false,
                                              validate_provider_config: false).inbox
      create(:contact_inbox, contact: pessoa, inbox: outra_caixa, source_id: '551187654321').destroy!
      expect(da_pessoa.seguros).to contain_exactly(apolice)

      sem_telefone = create(:contact, account: account, phone_number: nil)
      create(:contact_inbox, contact: sem_telefone, inbox: create(:inbox, account: account)).destroy!
      expect(sem_telefone.reload.additional_attributes).not_to have_key(Carteira::TelefoneDeclarado::CHAVE)
    end

    it 'trabalhar na empresa não mostra o seguro dela' do
      empresa = create(:company, account: account)
      pessoa.update!(company: empresa)
      create(:carteira_apolice, account: account, company: empresa, dono_documento: '11222333000181')

      expect(da_pessoa.seguros).to be_nil
      expect(da_pessoa.confirmar(cpf: '11.222.333/0001-81')).to eq(:empresa)
    end

    it 'quem também confirmou um CPF vê os dois, e o CPF de outra pessoa continua pedindo o segundo dado' do
      dela = create(:carteira_apolice, account: account, contact: pessoa, dono_documento: '11144477735')
      vinculo = create(:conversation, account: account, contact: pessoa, inbox: oficial,
                                      contact_inbox: create(:contact_inbox, contact: pessoa, inbox: oficial, source_id: '5511987654321'))
      escreve(cpf, vinculo)
      quem = described_class.new(account, vinculo.contact_inbox)

      expect(quem.confirmar(cpf: cpf)).to eq(:falta_dado)
      expect(quem.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:confirmado)
      expect(quem.seguros).to contain_exactly(dela, Carteira::Apolice.find_by!(dono_documento: cpf))
    end
  end

  describe 'por quanto tempo vale' do
    before { cliente.confirmar(cpf: cpf, placa: 'ABC1D23') }

    it 'segue valendo para quem continua conversando, mesmo sem falar de seguro' do
      3.times do
        travel(300.days)
        escreve('Oi')
      end

      expect(described_class.new(account, conversa.contact_inbox).documento).to eq(cpf)
    end

    it 'deixa de valer depois de 12 meses sem mensagem do cliente, e o CPF antigo da conversa não serve' do
      travel(367.days)
      escreve('Oi, troquei de número faz pouco')
      depois = described_class.new(account, conversa.contact_inbox)
      expect(depois.documento).to be_nil
      expect(depois.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:cpf_nao_escrito)

      escreve(cpf)
      expect(described_class.new(account, conversa.contact_inbox).confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:confirmado)
    end
  end

  it 'juntar as fichas não passa a confirmação de um número para o outro' do
    outra = create(:conversation, account: account, inbox: conversa.inbox)
    cliente.confirmar(cpf: cpf, placa: 'ABC1D23')
    ContactMergeAction.new(account: account, base_contact: outra.contact, mergee_contact: conversa.contact).perform

    expect(cliente.documento).to eq(cpf)
    expect(described_class.new(account, outra.contact_inbox).documento).to be_nil
  end

  it 'o CPF não aparece no inspect nem no JSON' do
    cliente.confirmar(cpf: cpf, placa: 'ABC1D23')

    expect(guardada.inspect + guardada.to_json).not_to include(cpf)
  end
end
