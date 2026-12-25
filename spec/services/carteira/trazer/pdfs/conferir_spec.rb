require 'rails_helper'

# E6.3 (#2899) — o lote de "Trazer por PDFs" depois de lido: o Conferir, o que a pessoa muda nele, a gravação pelo
# gravador único e o Desfazer pela regra da planilha. Os itens já vêm lidos, como o Carteira::LerItem os deixa: nada
# aqui chama a IA. Tudo fictício.
RSpec.describe Carteira::Trazer::Pdfs::Conferir do
  let(:account) { conta_com_carteira }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:leitura) do
    create(:carteira_leitura, account: account, user: user, estado: 'lida', totais: { Carteira::Leitura::DO_TRAZER => 2 })
  end
  let(:completo) do
    { 'tipo' => 'auto', 'seguradora' => 'Seguradora Exemplo', 'numero' => 'EX-000777', 'fim_vigencia' => '2027-05-01',
      'segurado_nome' => 'Pessoa Nova Exemplo', 'segurado_documento' => '52998224725', 'segurado_telefone' => '11900000077' }
  end

  def item(campos, duvidas = [], posicao: 0, estado: 'lido')
    item = create(:carteira_leitura_item, leitura: leitura, posicao: posicao, estado: estado, campos: campos, duvidas: duvidas)
    item.pdf.attach(io: StringIO.new('%PDF-1.4 exemplo'), filename: "pdf-#{posicao + 1}.pdf", content_type: 'application/pdf', identify: false)
    item
  end

  def conferir
    described_class.new(leitura.reload).call
  end

  def trazer!
    Carteira::Trazer::Pdfs::Trazer.new(leitura).call
    Carteira::Trazer::Pdfs::Gravar.new(leitura.reload).call
    leitura.reload
  end

  describe 'o Conferir' do
    it 'diz o que falta, o que conferir e quantos entram, sem dar o telefone por certo' do
      item(completo, %w[segurado_telefone])
      item(completo.except('fim_vigencia').merge('numero' => 'EX-000778'), %w[fim_vigencia segurado_telefone], posicao: 1)

      resposta = conferir
      expect(resposta).to include(estado: 'lida', total: 2, seguros: 1, pessoas: 1, pessoasNovas: 1, precisam: 2, porTipo: { 'auto' => 1 })
      faltando = resposta[:itens].find { |vista| vista[:posicao] == 2 }
      expect(faltando[:faltam]).to eq(['termina'])
      expect(faltando[:confira]).to eq([{ campo: 'telefone', valor: '11900000077' }])
    end

    it 'o PDF que a IA disse que não é apólice espera a pessoa; o que não deu para ler, não' do
      item({}, [], estado: 'recusado')
      item({}, [], posicao: 1, estado: 'falhou')

      expect(conferir).to include(recusados: 1, naoDeuParaLer: 1, seguros: 0, precisam: 1)
    end
  end

  describe Carteira::Trazer::Pdfs::MudarItem do
    it 'escreve o que faltou, confirma ou recusa o contato e deixa de fora' do
      faltando = item(completo.except('fim_vigencia'), %w[fim_vigencia segurado_telefone])

      described_class.new(faltando).call('campos' => { 'termina' => '2027-06-01' }, 'recusar' => ['telefone'])

      lido = Carteira::ItemLido.new(faltando.reload)
      expect(lido.certo('fim_vigencia')).to eq('2027-06-01')
      expect(lido.nao_achei?('segurado_telefone')).to be(true)

      described_class.new(faltando).call('fora' => true)
      expect(faltando.reload.estado).to eq('fora')
    end

    # #4222
    it 'o PDF que a pessoa disse que é a apólice entra com o que ela escreveu, e a palavra dela vai com ele' do
      em_duvida = item({}, [], estado: 'recusado')
      expect { described_class.new(em_duvida).call('campos' => { 'tipo' => 'auto' }) }.to raise_error(CustomExceptions::CarteiraRecusa)

      described_class.new(em_duvida).call('eApolice' => true)
      vista = Carteira::Trazer::Pdfs::Conferir.new(leitura.reload).call
      expect(vista[:itens].sole).to include(estado: 'lido', faltam: contain_exactly('tipo', 'seguradora', 'termina', 'nome'))

      described_class.new(em_duvida).call('campos' => { 'tipo' => 'auto', 'seguradora' => 'Seguradora Exemplo', 'termina' => '2027-05-01',
                                                        'nome' => 'Pessoa Escrita Exemplo' })
      trazer!

      apolice = Carteira::Apolice.find_by!(account_id: account.id, leitura_id: leitura.id)
      expect(apolice.contact.name).to eq('Pessoa Escrita Exemplo')
      expect(apolice).to have_attributes(coberturas: { 'e_apolice' => {} }, coberturas_do_pdf: apolice.pdf.blob_id)
    end

    # #4222: o leitor aceitou o papel pelo cadastro, que não diz o CPF.
    it 'o PDF sem CPF de um seguro que já está na carteira entra nele, na mesma ficha; com outro nome, não' do
      marina = create(:contact, account: account, name: 'Marina Exemplo de Souza')
      seguro = criar_apolice(marina, seguradora: 'Seguradora Exemplo', numero: 'EX-000777', fim_vigencia: '2027-05-01')
      sem_cpf = completo.except('segurado_documento', 'segurado_telefone')
      certo = item(sem_cpf.merge('segurado_nome' => 'MARINA EXEMPLO DE SOUZA'))
      outro = item(sem_cpf.merge('segurado_nome' => 'Renata Amostra Lima'), posicao: 1)

      expect { trazer! }.not_to change(account.contacts, :count)
      expect(certo.reload).to have_attributes(estado: 'trazido', apolice: seguro, contact: marina)
      expect(seguro.reload.pdf).to be_attached
      expect(outro.reload.estado).to eq('nao_entrou')
    end

    it 'recusa data antes do começo, tipo desconhecido e lote já trazido' do
      lido = item(completo.merge('inicio_vigencia' => '2026-05-01'))

      [[{ 'campos' => { 'termina' => '2026-01-01' } }, 'termina_antes'], [{ 'campos' => { 'tipo' => 'barco' } }, 'campo_invalido']]
        .each do |pedido, codigo|
          expect { described_class.new(lido).call(pedido) }
            .to raise_error(CustomExceptions::CarteiraRecusa) { |erro| expect(erro.codigo).to eq(codigo) }
        end
      leitura.update!(estado: 'trazida')
      expect { described_class.new(lido.reload).call('fora' => true) }
        .to raise_error(CustomExceptions::CarteiraRecusa) { |erro| expect(erro.codigo).to eq('leitura_fechada') }
    end
  end

  describe 'trazer' do
    # #4066
    it 'sem CPF, a pessoa achada só pelo e-mail fica marcada no seguro; pelo telefone, não' do
      pessoa = create(:contact, account: account, phone_number: '+5511900000088', email: 'pessoa.exemplo@exemplo.com.br')
      sem_cpf = completo.except('segurado_documento').merge('segurado_email' => pessoa.email)
      item(sem_cpf)
      item(sem_cpf.merge('numero' => 'EX-000778', 'segurado_telefone' => '11900000088'), posicao: 1)
      trazer!

      marcados = %w[EX-000777 EX-000778].map do |numero|
        Carteira::SoPeloEmail.dos(Carteira::Apolice.where(account_id: account.id, contact: pessoa, numero: numero)).exists?
      end
      expect(marcados).to eq([true, false])
    end

    it 'cria a pessoa e o seguro pelo gravador único, sem o telefone que ninguém confirmou' do
      item(completo, %w[segurado_telefone])

      expect(trazer!.estado).to eq('trazida')
      apolice = Carteira::Apolice.find_by!(account_id: account.id, numero: 'EX-000777')
      expect([apolice.origem, apolice.leitura_id, apolice.pdf.attached?, apolice.dono_documento]).to eq(['pdf', leitura.id, true, '52998224725'])
      expect(apolice.contact.name).to eq('Pessoa Nova Exemplo')
      expect(apolice.contact.phone_number).to be_nil
      expect(Relacionamentos::Documentos.new(account).donos('52998224725')).to eq([apolice.contact])
      expect(leitura.totais).to include('seguros' => 1, 'pessoas' => 1, 'pessoas_novas' => 1)
    end

    it 'acha a pessoa da conta pelo documento e não cria outra; o mesmo segurado em dois PDFs vira uma pessoa' do
      existente = create(:contact, account: account, name: 'Pessoa Que Já Existe')
      Relacionamentos::Documentos.new(account).guardar(existente, '52998224725')
      item(completo)
      item(completo.merge('numero' => 'EX-000779', 'segurado_documento' => '11144477735'), posicao: 1)
      item(completo.merge('numero' => 'EX-000780', 'segurado_documento' => '11144477735'), posicao: 2)

      expect { trazer! }.to change(Contact, :count).by(1)
      expect(Carteira::Apolice.find_by!(numero: 'EX-000777').contact).to eq(existente)
      expect(Carteira::Apolice.where(numero: %w[EX-000779 EX-000780]).distinct.count(:contact_id)).to eq(1)
    end

    it 'com CPF lido que ninguém tem, o telefone igual ao de um cliente não casa: nasce outra pessoa, e o telefone fica com o dono' do
      numero = Crm::BookingV2::PhoneLookup.normalize('11900000077')
      dono = create(:contact, account: account, name: 'Dono Do Telefone', phone_number: numero)
      item(completo)

      expect { trazer! }.to change(Contact, :count).by(1)
      pessoa = Carteira::Apolice.find_by!(account_id: account.id, numero: 'EX-000777').contact
      expect([pessoa == dono, pessoa.phone_number, dono.reload.phone_number]).to eq([false, nil, numero])
    end

    # #4148: o CPF não está em ficha nenhuma, mas a corretora já tem a pessoa.
    describe 'com CPF lido que não está em nenhuma ficha' do
      let(:numero) { Crm::BookingV2::PhoneLookup.normalize('11900000077') }
      let(:pessoa) { create(:contact, account: account, name: 'pessoa nova  exemplo', phone_number: numero) }

      def do_lote(numero = 'EX-000777') = Carteira::Apolice.find_by!(account_id: account.id, numero: numero)

      def em_duvida?(apolice) = Carteira::SoPeloEmail.dos(Carteira::Apolice.where(id: apolice.id)).exists?

      it 'o nome completo e o telefone da ficha bastam, mesmo sem ninguém confirmar o telefone, e a ficha não muda' do
        pessoa
        item(completo, %w[segurado_telefone])

        expect(conferir).to include(pessoas: 1, pessoasNovas: 0)
        expect { trazer! }.not_to change(Contact, :count)
        expect(do_lote).to have_attributes(contact: pessoa, dono_documento: '52998224725')
        expect(em_duvida?(do_lote)).to be(false)
        expect(Relacionamentos::Documentos.new(account).ler(pessoa)).to be_nil
      end

      it 'pelo nome e pelo e-mail também, mas o agente não mostra o seguro só pelo número' do
        pessoa.update!(email: 'pessoa.exemplo@exemplo.com.br')
        item(completo.merge('segurado_telefone' => nil, 'segurado_email' => 'Pessoa.Exemplo@exemplo.com.br'), %w[segurado_email])

        expect { trazer! }.not_to change(Contact, :count)
        expect(do_lote.contact).to eq(pessoa)
        expect(em_duvida?(do_lote)).to be(true)
      end

      it 'acha a ficha pelo seguro que já está na carteira, e o seguro não é recusado nem repetido' do
        da_planilha = criar_apolice(pessoa, seguradora: 'Seguradora Exemplo', numero: 'EX-000777', fim_vigencia: Date.new(2027, 5, 1))
        pessoa.update!(name: 'Como Está No Celular', phone_number: nil)
        item(completo)

        expect { trazer! }.not_to change(Contact, :count)
        expect(leitura.totais).to include('seguros' => 1, 'nao_entraram' => 0)
        expect(da_planilha.reload.dono_documento).to eq('52998224725')
      end

      it 'acha a ficha por outro seguro do mesmo CPF; se esse chegou só pelo e-mail, o novo também fica em dúvida' do
        outro = criar_apolice(pessoa, numero: 'EX-ANTIGO', dono_documento: '52998224725')
        outro.eventos.create!(tipo: 'chegou_planilha', quando: Time.current, valores: {})
        pessoa.update!(phone_number: nil)
        item(completo)
        trazer!
        expect(do_lote.contact).to eq(pessoa)
        expect(em_duvida?(do_lote)).to be(false)

        do_lote.destroy!
        Carteira::SoPeloEmail.duvidar(outro)
        leitura.itens.destroy_all
        leitura.update!(estado: 'lida')
        item(completo.merge('numero' => 'EX-000778'))
        trazer!
        expect(do_lote('EX-000778').contact).to eq(pessoa)
        expect(em_duvida?(do_lote('EX-000778'))).to be(true)
      end

      it 'o seguro do mesmo CPF guardado na ficha de outro nome não faz o agente mostrar o novo só pelo número' do
        pessoa.update!(name: 'Quem Paga o Seguro')
        criar_apolice(pessoa, numero: 'EX-ANTIGO', dono_documento: '52998224725')
        item(completo)
        trazer!

        expect(do_lote.contact).to eq(pessoa)
        expect(em_duvida?(do_lote)).to be(true)
      end

      it 'a ficha que tem só o primeiro nome do segurado é dele; com parte do nome, pode ser o pai, e o novo fica em dúvida' do
        segurado = completo.merge('segurado_nome' => 'José Souza Filho', 'segurado_telefone' => nil)
        criar_apolice(pessoa, numero: 'EX-ANTIGO', dono_documento: '52998224725')
        pessoa.update!(name: 'José')
        item(segurado)
        pessoa_do_item = Carteira::Trazer::Pdfs::PessoaDoItem.new(account)
        lido = Carteira::ItemLido.new(leitura.itens.last)
        expect(pessoa_do_item.da_conta(lido)).to have_attributes(pessoa: pessoa, duvida: false)

        pessoa.update!(name: 'José Souza')
        expect(pessoa_do_item.da_conta(lido)).to have_attributes(pessoa: pessoa, duvida: true)
      end

      it 'a ficha com o primeiro e o último nome do segurado também é dele' do
        criar_apolice(pessoa, numero: 'EX-ANTIGO', dono_documento: '52998224725')
        pessoa.update!(name: 'Maria Silva')
        item(completo.merge('segurado_nome' => 'MARIA APARECIDA SILVA', 'segurado_telefone' => nil))
        achada = Carteira::Trazer::Pdfs::PessoaDoItem.new(account).da_conta(Carteira::ItemLido.new(leitura.itens.last))
        expect(achada).to have_attributes(pessoa: pessoa, duvida: false)
      end

      it 'o seguro que a corretora já tinha posto na ficha de outro nome continua como estava, mesmo quando o PDF diz de quem ele é' do
        pessoa.update!(name: 'Quem Paga o Seguro')
        da_planilha = criar_apolice(pessoa, seguradora: 'Seguradora Exemplo', numero: 'EX-000777', fim_vigencia: Date.new(2027, 5, 1))
        da_planilha.eventos.create!(tipo: 'chegou_planilha', quando: Time.current, valores: { 'arquivo' => 'lista.xlsx' })
        item(completo)
        trazer!
        expect(da_planilha.reload.dono_documento).to eq('52998224725')
        expect(em_duvida?(da_planilha)).to be(false)

        Carteira::Trazer::Pdfs::Desfazer.new(leitura, quem: user).pedir
        Carteira::Trazer::Pdfs::Desfazer.new(leitura.reload).call
        expect(da_planilha.reload.dono_documento).to be_nil
        expect(da_planilha.eventos.sole.valores).to eq('arquivo' => 'lista.xlsx')
      end

      it 'o PDF do seguro que já está numa ficha fica nela, mesmo quando outro PDF do lote acha a ficha da pessoa' do
        pessoa
        quem_paga = create(:contact, account: account, name: 'Quem Paga o Seguro')
        auto = criar_apolice(quem_paga, seguradora: 'Seguradora Exemplo', numero: 'EX-000777', fim_vigencia: Date.new(2027, 5, 1))
        item(completo.merge('segurado_telefone' => nil))
        item(completo.merge('numero' => 'EX-000778'), posicao: 1)
        trazer!

        expect(leitura.totais).to include('seguros' => 2, 'nao_entraram' => 0)
        expect([auto.reload.contact, do_lote('EX-000778').contact]).to eq([quem_paga, pessoa])
      end

      it 'o telefone que só um dos PDFs traz serve para os outros do mesmo CPF, em qualquer ordem' do
        pessoa
        item(completo.merge('numero' => 'EX-000778', 'segurado_telefone' => nil))
        item(completo, posicao: 1)
        item(completo.merge('numero' => 'EX-000779', 'segurado_telefone' => nil), posicao: 2)

        expect(conferir).to include(pessoas: 1, pessoasNovas: 0)
        expect { trazer! }.not_to change(Contact, :count)
        expect(%w[EX-000777 EX-000778 EX-000779].map { |numero| do_lote(numero).contact }.uniq).to eq([pessoa])
      end

      it 'o seguro que chegou à ficha só pelo e-mail, trazido com o CPF, continua em dúvida' do
        do_email = criar_apolice(pessoa, seguradora: 'Seguradora Exemplo', numero: 'EX-000777', fim_vigencia: Date.new(2027, 5, 1))
        do_email.eventos.create!(tipo: 'chegou_planilha', quando: Time.current, valores: { Carteira::SoPeloEmail::CHAVE => true })
        item(completo)
        trazer!

        expect(em_duvida?(do_email)).to be(true)
      end

      it 'a ficha com outro CPF, ou com o seguro de outro CPF, não é dele' do
        Relacionamentos::Documentos.new(account).guardar(pessoa, '11144477735')
        item(completo)
        expect(conferir).to include(pessoasNovas: 1)

        Relacionamentos::Documento.where(account_id: account.id).destroy_all
        criar_apolice(pessoa, numero: 'EX-OUTRO', dono_documento: '11144477735')
        expect(conferir).to include(pessoasNovas: 1)
      end

      it 'o nome parecido, com o mesmo telefone, é de outra pessoa' do
        pessoa.update!(name: 'Pessoanova Exemplo')
        item(completo)

        expect(conferir).to include(pessoasNovas: 1)
      end

      it 'um nome só, com o mesmo telefone, não basta' do
        pessoa.update!(name: 'Pessoa')
        item(completo.merge('segurado_nome' => 'Pessoa'))

        expect(conferir).to include(pessoasNovas: 1)
      end
    end

    it 'sem CPF lido, o telefone que a pessoa confirmou casa com o cliente da conta' do
      dono = create(:contact, account: account, name: 'Dono Do Telefone', phone_number: Crm::BookingV2::PhoneLookup.normalize('11900000077'))
      item(completo.except('segurado_documento'))

      expect { trazer! }.not_to change(Contact, :count)
      expect(Carteira::Apolice.find_by!(account_id: account.id, numero: 'EX-000777').contact).to eq(dono)
    end

    it 'dois PDFs sem documento e com o mesmo nome são duas pessoas' do
      sem_documento = completo.except('segurado_documento', 'segurado_telefone')
      item(sem_documento)
      item(sem_documento.merge('numero' => 'EX-000779'), posicao: 1)

      expect(conferir).to include(seguros: 2, pessoas: 2, pessoasNovas: 2)
      expect { trazer! }.to change(Contact, :count).by(2)
    end

    it 'falha inesperada de um PDF: só ele não entra, o lote termina e o registro leva só a classe e o id' do
      item(completo)
      item(completo.merge('numero' => 'EX-000779', 'segurado_documento' => '11144477735', 'segurado_telefone' => '11900000078'), posicao: 1)
      chamadas = 0
      allow(Carteira::Guardar).to receive(:new).and_wrap_original do |original, *args, **kwargs|
        gravador = original.call(*args, **kwargs)
        chamadas += 1
        allow(gravador).to receive(:call).and_raise(IOError, 'texto do cliente') if chamadas == 1
        gravador
      end
      allow(Rails.logger).to receive(:warn)

      expect(trazer!.estado).to eq('trazida')
      expect(leitura.itens.order(:posicao).pluck(:estado)).to eq(%w[nao_entrou trazido])
      expect(leitura.totais).to include('seguros' => 1, 'nao_entraram' => 1, 'motivo_falha' => 1)
      expect(Rails.logger).to have_received(:warn).with(a_string_including('IOError'))
      expect(Rails.logger).not_to have_received(:warn).with(a_string_including('texto do cliente'))
    end

    it 'recusa trazer enquanto lê e quando nada está pronto' do
      item(completo.except('tipo'), %w[tipo])

      expect { Carteira::Trazer::Pdfs::Trazer.new(leitura).call }
        .to raise_error(CustomExceptions::CarteiraRecusa) { |erro| expect(erro.codigo).to eq('nada_para_trazer') }
    end
  end

  describe Carteira::Trazer::Pdfs::Desfazer do
    it 'o seguro que já existia volta sem o dono que o lote pôs (#4030)' do
      pessoa = create(:contact, account: account)
      Relacionamentos::Documentos.new(account).guardar(pessoa, '52998224725')
      ja_existia = criar_apolice(pessoa, seguradora: 'Seguradora Exemplo', numero: 'EX-000777', fim_vigencia: Date.new(2027, 5, 1))
      item(completo)
      trazer!
      expect(ja_existia.reload).to have_attributes(origem: 'pdf', dono_documento: '52998224725')

      described_class.new(leitura, quem: user).pedir
      described_class.new(leitura.reload).call

      expect(ja_existia.reload).to have_attributes(origem: 'planilha', dono_documento: nil)
    end

    # #4148
    describe 'o dono do seguro que já existia' do
      let(:pessoa) { create(:contact, account: account) }
      let(:seguro) do
        criar_apolice(pessoa, seguradora: 'Seguradora Exemplo', numero: 'EX-000777', fim_vigencia: Date.new(2027, 5, 1), origem: 'pdf',
                              tipo: 'auto', dono_documento: '11144477735')
      end

      before { Relacionamentos::Documentos.new(account).guardar(pessoa, '52998224725') }

      def desfazer!
        described_class.new(leitura, quem: user).pedir
        described_class.new(leitura.reload).call
      end

      it 'volta a ser o de antes, e o documento não fica escrito no item' do
        seguro
        item(completo)
        trazer!
        expect(seguro.reload.dono_documento).to eq('52998224725')
        expect(leitura.itens.sole.campos.to_json).not_to include('11144477735')

        desfazer!
        expect(seguro.reload.dono_documento).to eq('11144477735')
      end

      it 'volta também quando o lote só mudou o dono, sem passo na história' do
        guardar_pdf_na(seguro)
        item(completo)
        trazer!
        expect([seguro.reload.dono_documento, seguro.eventos.count]).to eq(['52998224725', 0])
        expect(described_class.new(leitura).previa).to include(voltam: 1, ficam: 0)

        desfazer!
        expect(seguro.reload.dono_documento).to eq('11144477735')
        expect(seguro.pdf).to be_attached
        expect(leitura.reload.totais).to include('ficaram_seguros' => 0)
      end

      it 'desfeito o lote de depois, o de antes também se desfaz' do
        seguro.update!(dono_documento: '52998224725')
        de_depois = create(:carteira_leitura, account: account, user: user)
        [[leitura, '11144477735', '12345678909'], [de_depois, '12345678909', '52998224725']].each.with_index(1) do |(lote, antes, dono), em|
          marca = { 'antes' => Carteira::DonoDoSeguro.lacrar(antes), 'mudou' => true, 'numero' => seguro.numero_chave, 'em' => em }
          lote.update!(estado: 'trazida', confirmada_em: (3 - em).hours.ago)
          create(:carteira_leitura_item, leitura: lote, estado: 'igual', apolice: seguro,
                                         campos: { 'segurado_documento' => dono, Carteira::ItemLido::DONO_DE_ANTES => marca })
        end

        [[de_depois, '12345678909'], [leitura, '11144477735']].each do |lote, dono|
          described_class.new(lote, quem: user).pedir
          described_class.new(lote.reload).call
          expect(seguro.reload.dono_documento).to eq(dono)
        end
      end

      it 'trocado por outra pessoa depois do lote, fica como ela deixou' do
        seguro
        item(completo)
        trazer!
        seguro.reload.update!(dono_documento: '12345678909')

        desfazer!
        expect(seguro.reload.dono_documento).to eq('12345678909')
        expect(seguro.pdf).not_to be_attached
      end

      it 'com dois PDFs do mesmo seguro, volta ao de antes do primeiro gravado, seja qual for a posição deles' do
        seguro.update!(dono_documento: '12345678909')
        [[1, '52998224725', '11144477735'], [0, '12345678909', '52998224725']].each.with_index(1) do |(posicao, dono, antes), em|
          marca = { 'antes' => Carteira::DonoDoSeguro.lacrar(antes), 'mudou' => true, 'numero' => 'EX000777', 'em' => em }
          item({ 'segurado_documento' => dono, Carteira::ItemLido::DONO_DE_ANTES => marca }, posicao: posicao, estado: 'trazido')
            .update!(apolice: seguro)
        end

        volta = Carteira::Trazer::Pdfs::SegurosDoLote.new(leitura).volta(seguro)
        expect(volta).to eq(colunas: { dono_documento: '11144477735' }, tirar_pdf: false)
      end

      it 'quando o lote só trouxe o PDF, o dono lido nele sai junto' do
        seguro.eventos.create!(tipo: Carteira::Pdf::ANEXADO, quando: Time.current, valores: { 'leitura' => leitura.id })

        volta = Carteira::Trazer::Pdfs::SegurosDoLote.new(leitura).volta(seguro)
        expect(volta).to eq(colunas: { dono_documento: nil }, tirar_pdf: true)
      end

      it 'no seguro que outra busca criou, o dono que ela trouxe fica' do
        leitura.update!(confirmada_em: Time.current)
        seguro.update!(leitura: create(:carteira_leitura, account: account, confirmada_em: 1.day.ago))
        seguro.eventos.create!(tipo: Carteira::Pdf::ANEXADO, quando: Time.current, valores: { 'leitura' => leitura.id })

        expect(Carteira::Trazer::Pdfs::SegurosDoLote.new(leitura).volta(seguro)).to eq(colunas: {}, tirar_pdf: true)
      end

      it 'e o dono que já estava no seguro antes do PDF fica' do
        volta_do_pdf = { Carteira::Pdf::Desfazer::CHAVE => { 'dono' => Carteira::DonoDoSeguro.lacrar(nil),
                                                             'dono_depois' => Carteira::DonoDoSeguro.lacrar('52998224725') } }
        passo = seguro.eventos.create!(tipo: Carteira::Pdf::ANEXADO, quando: Time.current, valores: { 'leitura' => leitura.id, **volta_do_pdf })
        lote = Carteira::Trazer::Pdfs::SegurosDoLote.new(leitura)

        seguro.update!(dono_documento: '11144477735')
        expect(lote.volta(seguro)).to eq(colunas: {}, tirar_pdf: true)
        seguro.update!(dono_documento: '52998224725')
        expect(lote.volta(seguro)).to eq(colunas: { dono_documento: nil }, tirar_pdf: true)
        expect(passo.reload.valores.to_json).not_to include('52998224725')
      end

      it 'do seguro que mudou de número depois, fica o de agora' do
        guardar_pdf_na(seguro)
        item(completo)
        trazer!
        seguro.reload.update!(numero: 'EX-CORRIGIDO', numero_chave: Carteira::Chave.numero('EX-CORRIGIDO'))

        desfazer!
        expect(seguro.reload.dono_documento).to eq('52998224725')
      end

      it 'o cancelado não conta como mudado pelo lote' do
        seguro.update!(cancelado_em: Time.current)
        item(completo)
        trazer!

        expect(described_class.new(leitura).previa).to include(voltam: 0, ficam: 0)
      end

      it 'no lote trazido antes de se guardar o dono, sai o que ele pôs' do
        seguro
        item(completo)
        trazer!
        um = leitura.itens.sole
        um.update!(campos: um.campos.except(Carteira::ItemLido::DONO_DE_ANTES))

        desfazer!
        expect(seguro.reload.dono_documento).to be_nil
      end
    end

    it 'tira o seguro e a pessoa em que ninguém mexeu, e deixa o que alguém cuidou' do
      item(completo)
      item(completo.merge('numero' => 'EX-000781', 'segurado_documento' => '11144477735', 'segurado_nome' => 'Outra Pessoa',
                          'segurado_telefone' => '11900000078'), posicao: 1)
      trazer!
      cuidado = Carteira::Apolice.find_by!(numero: 'EX-000781')
      cuidado.update!(corrigido_a_mao: ['bem'], bem: 'Carro')

      expect(described_class.new(leitura).previa).to include(saem: 1, ficam: 1, pessoasSaem: 1, pessoasFicam: 1)
      described_class.new(leitura, quem: user).pedir
      expect { described_class.new(leitura.reload).call }.to have_enqueued_job(ActiveStorage::PurgeJob)

      expect(Carteira::Apolice.exists?(numero: 'EX-000777')).to be(false)
      expect(Contact.exists?(name: 'Pessoa Nova Exemplo')).to be(false)
      expect(cuidado.reload).to be_persisted
      expect(Contact.exists?(cuidado.contact_id)).to be(true)
      expect(leitura.reload.estado).to eq('desfeita')
    end

    it 'deixa o seguro que o lote criou e que uma lista de planilha trouxe de novo depois, e a pessoa dele' do
      item(completo)
      trazer!
      apolice = Carteira::Apolice.find_by!(numero: 'EX-000777')
      apolice.eventos.create!(tipo: 'chegou_de_novo', quando: Time.current, user: user, valores: { arquivo: 'carteira-exemplo.csv' },
                              mudancas: [{ 'campo' => 'bem', 'antes' => nil, 'depois' => 'Carro Exemplo 2024' }])

      expect(described_class.new(leitura).previa).to include(saem: 0, ficam: 1, pessoasSaem: 0, pessoasFicam: 1)
    end

    it 'não volta o seguro que o lote completou e que uma lista de planilha mudou depois' do
      pessoa = create(:contact, account: account, name: 'Pessoa Exemplo')
      Relacionamentos::Documentos.new(account).guardar(pessoa, '52998224725')
      antiga = criar_apolice(pessoa, seguradora: 'Seguradora Exemplo', numero: 'EX-000777', fim_vigencia: Date.new(2027, 5, 1), bem: nil)
      item(completo.merge('bem' => 'Carro Exemplo'))
      trazer!
      antiga.reload.eventos.create!(tipo: 'chegou_de_novo', quando: Time.current, user: user, valores: { arquivo: 'carteira-exemplo.csv' },
                                    mudancas: [{ 'campo' => 'valor', 'antes' => nil, 'depois' => 100 }])

      expect(described_class.new(leitura).previa).to include(saem: 0, voltam: 0)
    end

    it 'devolve ao que era o seguro que o lote só completou, e tira o PDF que ele pôs' do
      pessoa = create(:contact, account: account, name: 'Pessoa Exemplo')
      Relacionamentos::Documentos.new(account).guardar(pessoa, '52998224725')
      antiga = criar_apolice(pessoa, seguradora: 'Seguradora Exemplo', numero: 'EX-000777', fim_vigencia: Date.new(2027, 5, 1), bem: nil)
      item(completo.merge('bem' => 'Carro Exemplo'))
      trazer!
      expect(antiga.reload.bem).to eq('Carro Exemplo')

      described_class.new(leitura, quem: user).pedir
      expect { described_class.new(leitura.reload).call }.to have_enqueued_job(ActiveStorage::PurgeJob)

      antiga.reload
      expect([antiga.bem, antiga.origem, antiga.pdf.attached?]).to eq([nil, 'planilha', false])
      expect(Contact.exists?(pessoa.id)).to be(true)
    end
  end
end
