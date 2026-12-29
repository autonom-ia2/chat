require 'rails_helper'

# #4259 — a mensagem que já está no painel sem o id do WhatsApp não entra de novo, e a que o cliente mandou duas vezes continua
# entrando duas vezes. Os atrasos são os de casos reais; os textos, de exemplo.
RSpec.describe Waha::Trazidas::JaNoPainel, :aggregate_failures do
  include ActiveJob::TestHelper
  include_context 'with caixa que voltou'

  let(:trazida) { trazida_em_andamento }
  let(:hora) { Time.zone.parse('2026-12-02 12:07:23') }
  let!(:conversa) { conversa_da_caixa }

  def chegou(texto, atraso: 2.seconds, tipo: :incoming, onde: conversa, **atributos)
    ao_vivo(onde, tipo, hora: hora + atraso, content: texto, **atributos)
  end

  def pelo_celular(texto)
    chegou(texto, tipo: :outgoing, content_attributes: { 'external_echo' => true })
  end

  def arquivo(nome = 'avatar.png', formato = 'image/png')
    Rack::Test::UploadedFile.new(Rails.root.join('spec/assets', nome), formato)
  end

  def anexos(*tipos_e_arquivos)
    tipos_e_arquivos.map { |tipo, subido| Attachment.new(account_id: account.id, file_type: tipo, file: subido) }
  end

  def trazer(codigo, atraso: 0.seconds, arquivos: nil, **resto)
    gravar(trazida, do_historico(codigo, hora: hora + atraso, **resto), arquivos: arquivos)
  end

  # Quantas mensagens a conversa tem, dos dois lados.
  def no_painel
    Message.where(inbox_id: caixa.id, message_type: %i[incoming outgoing]).count
  end

  describe 'a que entrou na hora' do
    it 'não entra de novo: fica a que estava, só com o id, e nada muda na conversa nem avisa ninguém' do
      viva = chegou('Quero renovar')
      antes = [viva.reload.attributes.except('source_id'), conversa.reload.attributes]
      trazida
      allow(Rails.configuration.dispatcher).to receive(:dispatch)

      resultado = nil
      expect { resultado = trazer('A1', texto: 'Quero renovar') }.not_to have_enqueued_job

      expect(resultado).to have_attributes(nome: 'ja_existia', mensagem: viva)
      expect(viva.reload.source_id).to eq('A1')
      expect([viva.attributes.except('source_id'), conversa.reload.attributes]).to eq(antes)
      expect(Rails.configuration.dispatcher).not_to have_received(:dispatch)
      expect(no_painel).to eq(1)
      expect(trazida.reload).to have_attributes(trazidas: 0, ja_existiam: 1, falharam: 0)
    end

    it 'também está numa conversa antiga, já resolvida, do mesmo contato' do
      viva = chegou('Quero renovar')
      conversa.update!(status: :resolved)
      conversa_da_caixa(conversa.contact)

      expect(trazer('B1', texto: 'Quero renovar').mensagem).to eq(viva)
    end

    it 'a nossa, mandada pelo celular ou por outro sistema, traz um aviso no texto que o histórico não traz' do
      celular = pelo_celular("*📱 Enviado do WhatsApp*\n\nJá te respondo")
      sistema = pelo_celular("*📱 Enviado via API*\n\nSeu boleto chegou")

      expect(trazer('C1', texto: 'Já te respondo', nossa: true).mensagem).to eq(celular)
      expect(trazer('C2', texto: 'Seu boleto chegou', nossa: true).mensagem).to eq(sistema)
    end

    it 'a escrita no painel é gravada antes do envio e volta do WhatsApp com outra marcação' do
      do_painel = chegou("**Oi**, _tudo_ bem?\\\n- Veja [aqui](https://exemplo.com.br)", atraso: -20.seconds, tipo: :outgoing)

      resultado = trazer('D1', texto: "**Oi**, *tudo* bem?\n* Veja aqui (https://exemplo.com.br)", nossa: true)

      expect(resultado.mensagem).to eq(do_painel)
    end

    it 'a localização, que o painel transforma em mapa' do
      account.enable_features!(Waha::RichNative::FLAG)
      ponto = { 'waha_location' => { 'latitude' => -23.5, 'longitude' => -46.6, 'name' => 'Praça' } }
      Current.user = dono
      viva = chegou('Localização', content_attributes: ponto)
      Current.reset

      expect(trazer('E1', texto: 'Localização', content_attributes: ponto).mensagem).to eq(viva)
      expect(no_painel).to eq(1)
    end
  end

  it 'a editada depois é achada pelo texto original, que é o que o histórico pode trazer' do
    viva = chegou('Quero renovar o Onix')
    Waha::RichNative::Edits.apply!(viva, content: 'Quero renovar o Onix 2022', author: Waha::RichNative::Edits.contact_author(viva.sender_id))

    expect(trazer('E2', texto: 'Quero renovar o Onix').mensagem).to eq(viva)
  end

  it 'a que falhou no painel não chegou ao cliente: a mesma frase, mandada pelo celular, entra' do
    chegou('Segue o boleto', atraso: -8.seconds, tipo: :outgoing, status: :failed)

    expect(trazer('E3', texto: 'Segue o boleto', nossa: true).nome).to eq('criada')
  end

  describe 'arquivo' do
    it 'o mesmo arquivo não entra de novo, e outro arquivo na mesma hora entra' do
      viva = chegou(nil, attachments: anexos([:image, arquivo]))

      expect(trazer('F1', texto: nil, arquivos: [arquivo]).mensagem).to eq(viva)
      expect(trazer('F2', texto: nil, arquivos: [arquivo('sample.png')]).nome).to eq('criada')
      expect(Attachment.where(account_id: account.id).count).to eq(2)
    end

    it 'sem o arquivo no WhatsApp, vale a única do mesmo tipo; com duas, não dá para saber, e ela entra' do
      foto = { media_missing: { kind: 'image', caption: nil }, texto: nil }
      viva = chegou(nil, attachments: anexos([:image, arquivo]))
      expect(trazer('G1', **foto).mensagem).to eq(viva)

      %w[avatar.png sample.png].each { |nome| chegou(nil, atraso: 1.hour + 2.seconds, attachments: anexos([:image, arquivo(nome)])) }
      expect(trazer('G2', atraso: 1.hour, **foto).nome).to eq('criada')
    end

    it 'sem o arquivo, a legenda igual não basta: o texto solto não é a foto' do
      falta = { media_missing: { kind: 'image', caption: 'Comprovante' }, texto: 'Comprovante' }
      chegou('Comprovante')
      expect(trazer('G3', **falta).nome).to eq('criada')

      com_foto = chegou('Comprovante', atraso: 1.hour + 2.seconds, attachments: anexos([:image, arquivo]))
      expect(trazer('G4', atraso: 1.hour, **falta).mensagem).to eq(com_foto)
    end

    it 'sem o arquivo, três fotos diferentes mandadas depois não são cópias dela; três iguais são' do
      foto = { media_missing: { kind: 'image', caption: nil }, texto: nil }
      %w[avatar.png sample.png booking_small.jpg].each { |nome| chegou(nil, atraso: 5.minutes, attachments: anexos([:image, arquivo(nome)])) }
      expect(trazer('G6', **foto).nome).to eq('criada')

      copias = [424, 444, 462].map { |atraso| chegou(nil, atraso: 1.hour + atraso.seconds, attachments: anexos([:image, arquivo])) }
      expect(trazer('G7', atraso: 1.hour, **foto).mensagem).to eq(copias.first)
    end

    context 'when a conversa é um grupo' do
      let(:grupo) { '120363000000001@g.us' }
      let(:trazida) { trazida_em_andamento(com_grupos: true) }

      it 'duas fotos da mesma pessoa são duas, mesmo com o nome dela no texto' do
        nome = '👥 *Ana Souza (5511900000099@c.us)*'
        do_grupo = conversa_da_caixa(contato_da_caixa(quem: grupo))
        %w[avatar.png sample.png].each { |foto| chegou(nome, onde: do_grupo, attachments: anexos([:image, arquivo(foto)])) }

        criada = trazer('G5', quem: grupo, texto: nome, media_missing: { kind: 'image', caption: nome })

        expect(criada).to have_attributes(nome: 'criada', mensagem: have_attributes(conversation: do_grupo))
      end
    end

    it 'o áudio mandado pelo celular bem depois dos que saíram do painel é outro' do
      [1, 2].each do |quantos|
        do_painel = Array.new(quantos) { [:audio, arquivo('sample.mp3', 'audio/mpeg')] }
        chegou(nil, atraso: -45.seconds, tipo: :outgoing, attachments: anexos(*do_painel))
      end

      expect(trazer('H2', texto: nil, nossa: true, arquivos: [arquivo('sample.ogg', 'audio/ogg')]).nome).to eq('criada')
    end

    it 'o áudio que saiu do painel volta com outros bytes' do
      do_painel = chegou(nil, atraso: -4.seconds, tipo: :outgoing, attachments: anexos([:audio, arquivo('sample.mp3', 'audio/mpeg')]))

      expect(trazer('H1', texto: nil, nossa: true, arquivos: [arquivo('sample.ogg', 'audio/ogg')]).mensagem).to eq(do_painel)
    end

    it 'a do painel com texto e dois arquivos são três no WhatsApp, e nenhuma entra' do
      do_painel = chegou('Seguem as fotos', atraso: -4.seconds, tipo: :outgoing,
                                            attachments: anexos([:image, arquivo], [:image, arquivo('sample.png')]))

      partes = [trazer('I1', texto: 'Seguem as fotos', nossa: true), trazer('I2', texto: nil, nossa: true, arquivos: [arquivo]),
                trazer('I3', texto: nil, nossa: true, arquivos: [arquivo('sample.png')])]

      expect(partes.map(&:mensagem)).to all(eq(do_painel))
      expect(no_painel).to eq(1)
    end
  end

  describe 'a que entrou atrasada' do
    it 'repetida três vezes pelo conector: vale por uma, e não entra a quarta' do
      primeira, = [424, 444, 462].map { |segundos| chegou('Bom dia!', atraso: segundos.seconds) }

      expect(trazer('J1', texto: 'Bom dia!').mensagem).to eq(primeira)
      expect(no_painel).to eq(3)
    end

    it 'com a hora original escrita pelo conector: a mesma hora não entra, e outra hora entra' do
      viva = chegou("Vocês cobrem vidro?\n`🗓️ Hoje, 02 de dez. • 09:07 BRT`", atraso: 1825.seconds)

      expect(trazer('K1', atraso: -1.hour, texto: 'Vocês cobrem vidro?').nome).to eq('criada')
      expect(trazer('K2', texto: 'Vocês cobrem vidro?').mensagem).to eq(viva)
    end

    it 'a que traz outra hora escrita não é a que foi mandada quando ela chegou' do
      chegou("Sim\n`🗓️ Hoje, 02 de dez. • 08:52 BRT`")

      expect(trazer('K3', texto: 'Sim').nome).to eq('criada')
    end

    it 'três iguais bem depois, sem a hora original, foram mandadas de novo pelo cliente' do
      [0, 20, 40].each { |segundos| chegou('Oi', atraso: 20.minutes + segundos.seconds) }

      expect(trazer('J2', texto: 'Oi').nome).to eq('criada')
    end

    it 'igual, sozinha e minutos depois pode ser outra: a que faltava entra' do
      depois = chegou('Oi', atraso: 5.minutes)

      expect(trazer('L1', texto: 'Oi').nome).to eq('criada')
      expect(depois.reload.source_id).to be_nil
    end
  end

  describe 'a que o cliente mandou duas vezes' do
    it 'com uma só no painel, a outra entra' do
      viva = chegou('Oi')

      expect([trazer('M1', texto: 'Oi'), trazer('M2', atraso: 5.seconds, texto: 'Oi')].map(&:nome)).to eq(%w[ja_existia criada])
      expect(viva.reload.source_id).to eq('M1')
      expect(no_painel).to eq(2)
    end

    it 'a segunda, que se perdeu, não é a primeira, que chegou antes de ela ser mandada' do
      primeira = chegou('Oi')

      expect(trazer('M3', atraso: 5.seconds, texto: 'Oi').nome).to eq('criada')
      expect(primeira.reload.source_id).to be_nil
    end

    it 'com as duas no painel, cada uma acha a sua' do
      vivas = [chegou('Oi'), chegou('Oi', atraso: 12.seconds)]

      expect([trazer('N1', texto: 'Oi'), trazer('N2', atraso: 10.seconds, texto: 'Oi')].map(&:mensagem)).to eq(vivas)
    end
  end

  describe 'a que chegou ao vivo com o id do WhatsApp' do
    it 'é achada pelo id, com qualquer texto e atraso, e nada muda nela' do
      viva = chegou('Texto que o conector mudou', atraso: 3.hours, source_id: 'Q1')
      foto = chegou(nil, atraso: 2.hours, source_id: 'Q2', attachments: anexos([:image, arquivo]))
      antes = [viva, foto].map { |mensagem| mensagem.reload.attributes }

      trazidas = [trazer('Q1', texto: 'Quero renovar'), trazer('Q2', texto: nil, media_missing: { kind: 'image', caption: nil })]

      expect(trazidas).to all(have_attributes(nome: 'ja_existia'))
      expect(trazidas.map { |resultado| resultado.mensagem.reload.attributes }).to eq(antes)
    end

    it 'a de lista de transmissão, com o mesmo id para cada pessoa, entra em cada conversa' do
      trazer('Q3', texto: 'Feliz Natal', nossa: true)
      para_outro = trazer('Q3', texto: 'Feliz Natal', nossa: true, quem: '5511900000077@c.us')

      expect(para_outro.nome).to eq('criada')
      expect(trazer('Q3', texto: 'Feliz Natal', nossa: true, quem: '5511900000077@c.us').mensagem).to eq(para_outro.mensagem)
    end

    it 'não responde por outra, mesmo igual e no mesmo segundo' do
      chegou('Oi', source_id: 'R2')

      expect(trazer('R1', texto: 'Oi').nome).to eq('criada')
    end
  end

  # Uma caixa que ficou dias fora: quase tudo falta de verdade, e pouca coisa já está no painel.
  describe 'um período em que faltam mensagens' do
    let(:trazida) { trazida_em_andamento(com_grupos: true) }
    let(:foto_expirada) { { texto: nil, media_missing: { kind: 'image', caption: nil } } }

    it 'entra tudo o que falta, com texto repetido e foto sem legenda, e só as que já estavam ficam de fora' do
      vivas = [chegou('Bom dia', atraso: 1.day), chegou(nil, atraso: 1.day + 61.seconds, attachments: anexos([:image, arquivo]))]

      faltavam = [trazer('S1', texto: 'Bom dia'), trazer('S2', atraso: 30.seconds, **foto_expirada),
                  trazer('S3', atraso: 40.seconds, **foto_expirada), trazer('S4', atraso: 50.seconds, texto: nil, arquivos: [arquivo]),
                  trazer('S5', atraso: 2.minutes, texto: 'Bom dia', nossa: true)]
      estavam = [trazer('S7', atraso: 1.day - 1.second, texto: 'Bom dia'), trazer('S8', atraso: 1.day + 1.minute, **foto_expirada)]
      faltavam << trazer('S6', atraso: 1.day + 1.hour, texto: 'Bom dia')

      expect(faltavam.map(&:nome)).to all(eq('criada'))
      expect(estavam.map(&:mensagem)).to eq(vivas)
      expect(trazida.reload).to have_attributes(trazidas: 6, ja_existiam: 2, falharam: 0)
    end

    it 'com fotos sem legenda dos dois lados da que falta, ela entra e as outras ficam como estavam' do
      vivas = [chegou(nil, atraso: -20.seconds, attachments: anexos([:image, arquivo])),
               chegou(nil, atraso: 30.seconds, attachments: anexos([:image, arquivo('sample.png')]))]

      expect(trazer('T1', **foto_expirada).nome).to eq('criada')
      expect(vivas.map { |viva| viva.reload.source_id }).to eq([nil, nil])
    end

    it 'as do grupo entram, e a que já estava nele não' do
      grupo = '120363000000002@g.us'
      nome = '👥 *Ana Souza (5511900000099@c.us)*'
      viva = chegou("#{nome}\nBom dia, grupo", onde: conversa_da_caixa(contato_da_caixa(quem: grupo)))

      expect(trazer('U1', quem: grupo, texto: "#{nome}\nBom dia, grupo").mensagem).to eq(viva)
      expect([trazer('U2', atraso: 1.minute, quem: grupo, texto: "#{nome}\nBom dia, grupo"),
              trazer('U3', atraso: 2.minutes, quem: grupo, texto: nome, media_missing: { kind: 'image', caption: nome })].map(&:nome))
        .to all(eq('criada'))
    end
  end

  it 'texto igual do outro lado, de outro contato ou em nota interna não é a mesma mensagem' do
    outro = conversa_da_caixa(contato_da_caixa(quem: '5511900000077@c.us'))
    pelo_celular('Combinado')
    chegou('Combinado', onde: outro)
    chegou('Combinado', tipo: :outgoing, private: true)

    expect(trazer('O1', texto: 'Combinado').nome).to eq('criada')
  end

  it 'a que já respondia por uma mensagem é achada pelo id quando o conector repete a entrega' do
    viva = chegou('Quero renovar')

    expect(Array.new(2) { trazer('P1', texto: 'Quero renovar') }.map(&:mensagem)).to eq([viva, viva])
    expect(no_painel).to eq(1)
  end
end
