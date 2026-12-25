import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { nextTick, ref } from 'vue';
import SegurosAPI from 'dashboard/api/relacionamentosSeguros';
import DialogoAnexarPdf from '../../components/carteira/DialogoAnexarPdf.vue';
import GavetaDoSeguro from '../../components/carteira/GavetaDoSeguro.vue';
import LinhaDeSeguro from '../../components/carteira/LinhaDeSeguro.vue';
import LinhaDoSeguroNaFicha from '../../components/carteira/LinhaDoSeguroNaFicha.vue';
import OQueMudou from '../../components/carteira/OQueMudou.vue';
import { abrirPdf } from '../../carteira/abrirPdf';
import { pedacosQueDiferem } from '../../carteira/pdfParaConferir';
import { DO_RODAPE, rodapeDoSeguro } from '../../carteira/rodapeDoSeguro';
import { useFilaDePdfs } from '../../carteira/useFilaDePdfs';
import { SEM_ACESSO } from '../../ficha/falhas';
import { carteiraFonteReal } from '../../fonte/carteiraFonteReal';
import { aoMeioDia, assentar, daCarteira, recusa, textoDe } from './apoio';

// #4066 — o PDF guardado que está diferente do cadastro: o aviso no topo da
// gaveta, o rodapé que resolve com um toque, o "Desfazer", a apólice nova que o
// PDF trouxe e a fila de "Conferir". A fonte é de mentira.
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ({ value: { maximumFileUploadSize: 40 } }),
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', async () => ({
  default: (await import('./apoio')).DialogoFalso,
}));
vi.mock('dashboard/components-next/TeleportWithDirection.vue', async () => ({
  default: (await import('./apoio')).TeleportFalso,
}));
vi.mock('dashboard/api/relacionamentosSeguros', () => ({
  default: { seguro: vi.fn() },
}));
vi.mock('../../carteira/abrirPdf', () => ({ abrirPdf: vi.fn() }));

withFullI18n('pt_BR');

// 23/12/2026, às 10h de quem roda o teste.
const AGORA = new Date(2026, 11, 23, 10).getTime();
const IGUAL = {
  caso: 'igual',
  versao: 'v1',
  segurado: 'Marina Alves Prado',
  mudancas: [
    { campo: 'numero', antes: '0531.448-1', noPdf: '0531.484-1' },
    { campo: 'comeca', antes: null, noPdf: aoMeioDia(2026, 8, 10) },
  ],
};
const RENOVACAO = { ...IGUAL, caso: 'renovacao' };
const OUTRO = {
  caso: 'outro',
  versao: 'v1',
  segurado: 'Carlos Nogueira Lima',
  mudancas: [
    {
      campo: 'segurado',
      antes: 'Marina Alves Prado',
      noPdf: 'Carlos Nogueira Lima',
    },
  ],
};
const SEGURO = {
  id: 7,
  pessoaId: 23,
  pessoa: { id: 23, name: 'Marina Alves Prado', phone_number: null },
  segurado: { tipo: 'pessoa', id: 23, nome: 'Marina Alves Prado' },
  tipo: 'auto',
  ramoOriginal: null,
  seguradora: 'Seguradora Exemplo',
  numero: '0531.448-1',
  valor: 2480,
  bem: '',
  comeca: null,
  termina: aoMeioDia(2027, 3, 10),
  selo: 'ativo',
  dias: 77,
  origem: { tipo: 'planilha', arquivo: null, em: 1790000000 },
  temPdf: true,
  canceladoEm: null,
  corrigidoAMao: [],
  pdfParaConferir: IGUAL,
};
const CONFERIDO = { ...SEGURO, numero: '0531.484-1', pdfParaConferir: null };
const VENCE_LOGO = { ...SEGURO, termina: aoMeioDia(2027, 1, 5), dias: 13 };
const EM_RENOVACAO = {
  ...SEGURO,
  selo: 'em_renovacao',
  renovacao: { cardId: 88, desfecho: null },
};

describe('o que difere entre o cadastro e o PDF', () => {
  const marcado = (antes, noPdf) =>
    pedacosQueDiferem(antes, noPdf)
      .filter(({ difere }) => difere)
      .map(({ texto }) => texto);

  it('marca só o que mudou, e o texto do PDF continua inteiro', () => {
    const pedacos = pedacosQueDiferem('0531.448-1', '0531.484-1');

    expect(marcado('0531.448-1', '0531.484-1')).toEqual(['84']);
    expect(pedacos.map(({ texto }) => texto).join('')).toBe('0531.484-1');
    expect(marcado('10/03/2027', '10/08/2027')).toEqual(['8']);
  });

  it('ponto, traço, espaço e maiúscula não são diferença', () => {
    expect(marcado('ab 12-3', 'AB.123')).toEqual([]);
  });

  it('com tamanhos diferentes, não marca nada', () => {
    expect(marcado('1234', '12345')).toEqual([]);
  });
});

describe('o rodapé', () => {
  const rodape = (seguro, opcoes) =>
    rodapeDoSeguro(seguro, { agora: AGORA, ...opcoes });

  it('o PDF diferente vira o próximo passo', () => {
    expect(rodape(SEGURO, { caso: 'igual' })).toEqual({
      azul: DO_RODAPE.USAR_O_PDF,
      secundario: DO_RODAPE.GUARDAR_OUTRO_PDF,
      menu: [
        DO_RODAPE.MANTER_O_CADASTRO,
        DO_RODAPE.CORRIGIR,
        DO_RODAPE.APAGAR_PDF,
        DO_RODAPE.MARCAR_CANCELADO,
      ],
    });
  });

  it.each([
    ['renovacao', DO_RODAPE.GUARDAR_NOVA_DO_PDF, DO_RODAPE.GUARDAR_OUTRO_PDF],
    ['outro', DO_RODAPE.GUARDAR_OUTRO_PDF, DO_RODAPE.PDF_CERTO],
    ['numero', DO_RODAPE.GUARDAR_OUTRO_PDF, null],
    ['nao_e_apolice', DO_RODAPE.E_A_APOLICE, DO_RODAPE.GUARDAR_OUTRO_PDF],
  ])('no caso %s, o azul é %s', (caso, azul, secundario) => {
    expect(rodape(SEGURO, { caso })).toMatchObject({ azul, secundario });
  });

  it('só dá para manter o cadastro quando o servidor aceita', () => {
    const mantem = caso =>
      rodape(SEGURO, { caso }).menu.includes(DO_RODAPE.MANTER_O_CADASTRO);

    expect(['igual', 'renovacao'].every(mantem)).toBe(true);
    expect(['outro', 'numero', 'nao_e_apolice'].some(mantem)).toBe(false);
  });

  it('fora da fila, a ação do dia continua no azul e o PDF vai para o aviso', () => {
    const conversa = { caso: 'igual', podeConversar: true };

    expect(rodape(VENCE_LOGO, conversa)).toMatchObject({
      azul: DO_RODAPE.CONVERSAR,
      secundario: DO_RODAPE.VER_PDF,
      usarNoAviso: true,
    });
    expect(rodape(EM_RENOVACAO, { caso: 'igual' })).toMatchObject({
      azul: DO_RODAPE.RENOVOU,
      secundario: DO_RODAPE.NAO_RENOVOU,
      usarNoAviso: true,
    });
  });

  it('na fila, conferir vem primeiro e a ação do dia abre o "⋯"', () => {
    const { azul, menu } = rodape(EM_RENOVACAO, {
      caso: 'igual',
      naFila: true,
    });

    expect(azul).toBe(DO_RODAPE.USAR_O_PDF);
    expect(menu.slice(0, 2)).toEqual([
      DO_RODAPE.RENOVOU,
      DO_RODAPE.NAO_RENOVOU,
    ]);
  });

  describe('com outro na fila, ninguém fica preso num PDF que não resolve agora', () => {
    const NA_FILA = { naFila: true, temProximo: true };

    it('no caso numero, "Conferir o próximo" fica ao lado', () => {
      const { azul, secundario, menu } = rodape(SEGURO, {
        caso: 'numero',
        ...NA_FILA,
      });

      expect(azul).toBe(DO_RODAPE.GUARDAR_OUTRO_PDF);
      expect(secundario).toBe(DO_RODAPE.CONFERIR_PROXIMO);
      expect(menu).not.toContain(DO_RODAPE.CONFERIR_PROXIMO);
    });

    it.each(['igual', 'renovacao', 'outro', 'nao_e_apolice'])(
      'no caso %s, ele abre o "⋯", antes da ação do dia',
      caso => {
        const comProximo = rodape(EM_RENOVACAO, { caso, ...NA_FILA });
        const semProximo = rodape(EM_RENOVACAO, { caso, naFila: true });

        expect(comProximo).toEqual({
          ...semProximo,
          menu: [DO_RODAPE.CONFERIR_PROXIMO, ...semProximo.menu],
        });
      }
    );

    it('sem permissão ele já é o azul, e não se repete no "⋯"', () => {
      const { azul, menu } = rodape(SEGURO, {
        caso: 'renovacao',
        semPermissao: true,
        ...NA_FILA,
      });

      expect(azul).toBe(DO_RODAPE.CONFERIR_PROXIMO);
      expect(menu).not.toContain(DO_RODAPE.CONFERIR_PROXIMO);
    });
  });

  it('conferido, "Conferir o próximo" só na fila e com outro esperando', () => {
    const azul = opcoes => rodape(CONFERIDO, opcoes).azul;

    expect(azul({ naFila: true, temProximo: true })).toBe(
      DO_RODAPE.CONFERIR_PROXIMO
    );
    expect(azul({ naFila: true })).toBe(DO_RODAPE.VER_PDF);
    expect(azul({ temProximo: true })).toBe(DO_RODAPE.VER_PDF);
  });
});

describe('a gaveta', () => {
  let aberta;
  const abrir = async (seguro, fonte = {}, props = {}) => {
    aberta = mount(GavetaDoSeguro, {
      attachTo: document.body,
      props: {
        apoliceId: seguro.id,
        fonte: {
          usaDemo: false,
          seguro: vi.fn().mockResolvedValue(seguro),
          historia: vi.fn().mockResolvedValue([]),
          resumo: vi.fn().mockResolvedValue({}),
          ...fonte,
        },
        podeEditar: true,
        agora: AGORA,
        ...props,
      },
      global: { stubs: { transition: true } },
    });
    await assentar();
    return aberta;
  };
  const AVISO = daCarteira('pdf-para-conferir');
  const azul = w => w.get(daCarteira('gaveta-acao'));
  const clicar = async (w, seletor) => {
    await w.get(seletor).trigger('click');
    await assentar();
  };
  const noMenu = async (w, nome) => {
    await w
      .get(`${daCarteira('mais-do-seguro')} [aria-haspopup="menu"]`)
      .trigger('click');
    await clicar(w, `[role="menuitem"][data-acao="${nome}"]`);
  };
  const pergunta = w =>
    w
      .findAll('[data-dialogo-falso]')
      .find(d => d.find(daCarteira('pergunta-do-pdf')).exists());
  const confirmar = async w => {
    await pergunta(w).get(daCarteira('dialogo-confirmar')).trigger('click');
    await assentar();
  };
  const avisoVivo = w => textoDe(w, daCarteira('aviso-vivo'));
  const temAlerta = w => w.find(daCarteira('alerta-da-gaveta')).exists();

  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
  });
  afterEach(() => {
    vi.useRealTimers();
    aberta?.unmount();
    aberta = null;
  });

  it('mostra o que está no cadastro e no PDF, com o que difere marcado', async () => {
    const w = await abrir(SEGURO);

    expect(textoDe(w, `${AVISO} h3`)).toBe('O PDF está diferente do cadastro');
    const numero = w.get('[data-mudanca="numero"]');
    expect(textoDe(numero, '[data-valor="cadastro"]')).toBe('0531.448-1');
    expect(textoDe(numero, '[data-valor="pdf"]')).toBe('0531.484-1');
    expect(textoDe(numero, 'mark')).toBe('84');
    const comeca = w.get('[data-mudanca="comeca"]');
    expect(textoDe(comeca, '[data-valor="cadastro"]')).toBe('Em branco');
    expect(comeca.find('mark').exists()).toBe(false);
  });

  it('quem só pode ver não vê o aviso', async () => {
    const w = await abrir(SEGURO, {}, { podeEditar: false });

    expect(w.find(AVISO).exists()).toBe(false);
    expect(azul(w).text()).toBe('Ver PDF');
  });

  it('usa o PDF com a versão do aviso, e o "Desfazer" manda a mesma', async () => {
    const conferirPdf = vi.fn().mockResolvedValue(CONFERIDO);
    const desfazerConferencia = vi.fn().mockResolvedValue(SEGURO);
    const w = await abrir(SEGURO, { conferirPdf, desfazerConferencia });

    await clicar(w, daCarteira('gaveta-acao'));

    expect(conferirPdf).toHaveBeenCalledWith(7, { usar: 'pdf', versao: 'v1' });
    expect(w.find(AVISO).exists()).toBe(false);
    expect(avisoVivo(w)).toContain('Cadastro corrigido.');

    await clicar(w, daCarteira('desfazer'));

    expect(desfazerConferencia).toHaveBeenCalledWith(7, 'v1');
    expect(document.activeElement).toBe(w.get(`${AVISO} h3`).element);
    expect(w.emitted('mudou')).toHaveLength(2);
  });

  it('manter o cadastro mora no "⋯" e também se desfaz', async () => {
    const conferirPdf = vi.fn().mockResolvedValue(CONFERIDO);
    const w = await abrir(SEGURO, { conferirPdf });

    await noMenu(w, DO_RODAPE.MANTER_O_CADASTRO);

    expect(conferirPdf).toHaveBeenCalledWith(7, {
      usar: 'cadastro',
      versao: 'v1',
    });
    expect(avisoVivo(w)).toContain('Cadastro mantido.');
    expect(w.find(daCarteira('desfazer')).exists()).toBe(true);
  });

  it('o segundo toque, enquanto grava, não manda outro pedido', async () => {
    const conferirPdf = vi.fn(() => new Promise(() => {}));
    const w = await abrir(SEGURO, { conferirPdf });

    await clicar(w, daCarteira('gaveta-acao'));
    await clicar(w, daCarteira('gaveta-acao'));

    expect(conferirPdf).toHaveBeenCalledTimes(1);
  });

  // #4222
  it('"É a apólice" gira enquanto guarda, avisa, e o "Desfazer" devolve a pergunta', async () => {
    const emDuvida = {
      ...SEGURO,
      pdfParaConferir: {
        caso: 'nao_e_apolice',
        versao: 'v9',
        segurado: null,
        mudancas: [],
      },
    };
    let responder;
    const conferirPdf = vi.fn(
      () =>
        new Promise(resolve => {
          responder = resolve;
        })
    );
    const desfazerConferencia = vi.fn().mockResolvedValue(emDuvida);
    const w = await abrir(emDuvida, { conferirPdf, desfazerConferencia });
    expect(textoDe(w, `${AVISO} h3`)).toBe('Este PDF é a apólice?');

    await clicar(w, daCarteira('gaveta-acao'));
    expect(conferirPdf).toHaveBeenCalledWith(7, {
      usar: 'e_apolice',
      versao: 'v9',
    });
    expect(azul(w).find('.animate-spin').exists()).toBe(true);

    responder(CONFERIDO);
    await assentar();
    expect(w.find(AVISO).exists()).toBe(false);
    expect(avisoVivo(w)).toContain('Certo, é a apólice.');

    await clicar(w, daCarteira('desfazer'));
    expect(desfazerConferencia).toHaveBeenCalledWith(7, 'v9');
    expect(textoDe(w, `${AVISO} h3`)).toBe('Este PDF é a apólice?');
  });

  it('fora da fila, o seguro que vence logo usa o PDF pelo aviso, e o foco vai ao título', async () => {
    const conferirPdf = vi
      .fn()
      .mockResolvedValue({ ...VENCE_LOGO, pdfParaConferir: null });
    const w = await abrir(VENCE_LOGO, { conferirPdf }, { podeConversar: true });

    expect(azul(w).text()).toBe('Conversar com Marina');
    expect(w.find(daCarteira('ver-pdf-do-aviso')).exists()).toBe(false);
    await clicar(w, daCarteira('usar-o-pdf-no-aviso'));

    expect(conferirPdf).toHaveBeenCalledTimes(1);
    expect(document.activeElement).toBe(w.get('[data-view-title]').element);
  });

  it('se outra pessoa já conferiu, relê e conta, sem falar em erro', async () => {
    const w = await abrir(SEGURO, {
      seguro: vi
        .fn()
        .mockResolvedValueOnce(SEGURO)
        .mockResolvedValue(CONFERIDO),
      conferirPdf: vi.fn().mockRejectedValue(recusa('pdf_ja_conferido')),
    });

    await clicar(w, daCarteira('gaveta-acao'));

    expect(avisoVivo(w)).toBe('Este PDF já foi conferido. Atualizei a tela.');
    expect(temAlerta(w)).toBe(false);
    expect(w.find(AVISO).exists()).toBe(false);
    expect(w.find(daCarteira('desfazer')).exists()).toBe(false);
  });

  it('o "Desfazer" que não vale mais também relê', async () => {
    const w = await abrir(SEGURO, {
      conferirPdf: vi.fn().mockResolvedValue(CONFERIDO),
      desfazerConferencia: vi
        .fn()
        .mockRejectedValue(recusa('nada_para_desfazer')),
    });

    await clicar(w, daCarteira('gaveta-acao'));
    await clicar(w, daCarteira('desfazer'));

    expect(avisoVivo(w)).toBe('Não dá mais para desfazer. Atualizei a tela.');
    expect(temAlerta(w)).toBe(false);
  });

  it('se a conexão cai no "Desfazer", ele continua ali, e o segundo toque funciona', async () => {
    const desfazerConferencia = vi
      .fn()
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValue(SEGURO);
    const w = await abrir(SEGURO, {
      conferirPdf: vi.fn().mockResolvedValue(CONFERIDO),
      desfazerConferencia,
    });

    await clicar(w, daCarteira('gaveta-acao'));
    await clicar(w, daCarteira('desfazer'));

    expect(textoDe(w, daCarteira('alerta-da-gaveta'))).toBe(
      'Não consegui desfazer. Tente de novo.'
    );
    expect(avisoVivo(w)).toContain('Cadastro corrigido.');

    await clicar(w, daCarteira('desfazer'));

    expect(desfazerConferencia.mock.calls).toEqual([
      [7, 'v1'],
      [7, 'v1'],
    ]);
    expect(w.find(AVISO).exists()).toBe(true);
    expect(temAlerta(w)).toBe(false);
    expect(w.find(daCarteira('desfazer')).exists()).toBe(false);
  });

  it('"Ver PDF" que não abre não leva o "Desfazer" embora', async () => {
    abrirPdf.mockResolvedValueOnce(new Error('rede'));
    const w = await abrir(SEGURO, {
      conferirPdf: vi.fn().mockResolvedValue(CONFERIDO),
      seguro: vi
        .fn()
        .mockResolvedValueOnce(SEGURO)
        .mockResolvedValue(CONFERIDO),
    });

    await clicar(w, daCarteira('gaveta-acao'));
    await clicar(w, daCarteira('gaveta-acao'));

    expect(textoDe(w, daCarteira('alerta-da-gaveta'))).toBe(
      'Não consegui abrir o PDF. Tente de novo.'
    );
    expect(w.find(daCarteira('desfazer')).exists()).toBe(true);
  });

  it('o "Desfazer" do cancelamento também continua quando a conexão cai, e sai quando falta permissão', async () => {
    const voltarAAtivo = vi
      .fn()
      .mockRejectedValueOnce(new Error('rede'))
      .mockRejectedValue(Object.assign(new Error('401'), { name: SEM_ACESSO }));
    const w = await abrir(CONFERIDO, {
      cancelar: vi.fn().mockResolvedValue({ ...CONFERIDO, canceladoEm: 1 }),
      voltarAAtivo,
    });

    await noMenu(w, DO_RODAPE.MARCAR_CANCELADO);
    await clicar(w, daCarteira('desfazer'));
    expect(w.find(daCarteira('desfazer')).exists()).toBe(true);

    await clicar(w, daCarteira('desfazer'));
    expect(voltarAAtivo).toHaveBeenCalledTimes(2);
    expect(temAlerta(w)).toBe(true);
    expect(w.find(daCarteira('desfazer')).exists()).toBe(false);
  });

  it('quando não deu certo, diz e deixa tentar de novo', async () => {
    const w = await abrir(SEGURO, {
      conferirPdf: vi.fn().mockRejectedValue(new Error('500')),
    });

    await clicar(w, daCarteira('gaveta-acao'));

    expect(textoDe(w, daCarteira('alerta-da-gaveta'))).toBe(
      'Não consegui fazer isso. Tente de novo.'
    );
    expect(azul(w).text()).toBe('Usar o que está no PDF');
  });

  describe('o PDF não parece ser deste seguro', () => {
    const SEGURO_DE_OUTRO = { ...SEGURO, pdfParaConferir: OUTRO };

    it('"O PDF está certo" pergunta, com o nome que está no PDF', async () => {
      const conferirPdf = vi.fn().mockResolvedValue(CONFERIDO);
      const w = await abrir(SEGURO_DE_OUTRO, { conferirPdf });

      await clicar(w, daCarteira('pdf-certo'));

      expect(conferirPdf).not.toHaveBeenCalled();
      expect(pergunta(w).text()).toContain(
        'No PDF, o segurado é Carlos Nogueira Lima.'
      );
      await confirmar(w);

      expect(conferirPdf).toHaveBeenCalledWith(7, {
        usar: 'certo',
        versao: 'v1',
      });
      expect(avisoVivo(w)).toContain('PDF conferido.');
    });

    it('o "Voltar" do navegador fecha a pergunta, e o "sim" dela não vale para outro seguro', async () => {
      const conferirPdf = vi.fn();
      const seguro = vi.fn(async id =>
        id === 7 ? SEGURO_DE_OUTRO : { ...CONFERIDO, id }
      );
      const w = await abrir(SEGURO_DE_OUTRO, { conferirPdf, seguro });
      await clicar(w, daCarteira('pdf-certo'));
      const sim = pergunta(w).getComponent({ name: 'DialogoFalso' });

      await w.setProps({ apoliceId: 8 });
      await assentar();
      expect(pergunta(w)).toBeUndefined();

      sim.vm.$emit('confirm');
      await assentar();
      expect(conferirPdf).not.toHaveBeenCalled();
      expect(temAlerta(w)).toBe(false);
    });

    it('o "Voltar" também fecha a pergunta "Por que não renovou?"', async () => {
      const seguro = vi.fn(async id => ({ ...CONFERIDO, id }));
      const w = await abrir(CONFERIDO, { seguro });
      const motivo = w.getComponent({ name: 'DialogoMotivo' });
      motivo.vm.abrir();
      await assentar();
      expect(w.find(daCarteira('motivo')).exists()).toBe(true);

      await w.setProps({ apoliceId: 8 });
      await assentar();
      expect(w.find(daCarteira('motivo')).exists()).toBe(false);
    });

    it('a pergunta confirma o aviso de quando abriu, mesmo que ele já tenha saído', async () => {
      const conferirPdf = vi.fn().mockRejectedValue(recusa('pdf_ja_conferido'));
      const seguro = vi
        .fn()
        .mockResolvedValueOnce(SEGURO_DE_OUTRO)
        .mockResolvedValue(CONFERIDO);
      const w = await abrir(SEGURO_DE_OUTRO, { conferirPdf, seguro });
      await clicar(w, daCarteira('pdf-certo'));
      // A gaveta relê com a pergunta aberta: o aviso já saiu.
      abrirPdf.mockResolvedValueOnce(new Error('rede'));
      await clicar(w, daCarteira('ver-pdf-do-aviso'));
      expect(w.find(AVISO).exists()).toBe(false);

      await confirmar(w);

      expect(conferirPdf).toHaveBeenCalledWith(7, {
        usar: 'certo',
        versao: 'v1',
      });
      expect(avisoVivo(w)).toBe('Este PDF já foi conferido. Atualizei a tela.');
    });

    it('sem o nome no PDF, a pergunta vai sem a segunda frase', async () => {
      const w = await abrir({
        ...SEGURO,
        pdfParaConferir: { ...OUTRO, segurado: null, mudancas: [] },
      });

      await clicar(w, daCarteira('pdf-certo'));

      expect(pergunta(w).text()).toContain('Este PDF é mesmo deste seguro?');
      expect(pergunta(w).text()).not.toContain('o segurado é');
    });

    it('com o mesmo nome, diz que o CPF ou CNPJ é de outra pessoa', async () => {
      const w = await abrir({
        ...SEGURO,
        pdfParaConferir: {
          ...OUTRO,
          segurado: 'Marina Alves Prado',
          soODocumento: true,
          mudancas: [],
        },
      });

      expect(w.get(AVISO).text()).toContain(
        'O CPF ou CNPJ dele é de outra pessoa. Guarde aqui o PDF certo.'
      );
      await clicar(w, daCarteira('pdf-certo'));
      expect(pergunta(w).text()).not.toContain('o segurado é');
    });

    it('o que sobrou de diferente aparece no mesmo lugar, com a versão nova', async () => {
      const conferirPdf = vi
        .fn()
        .mockResolvedValueOnce({
          ...SEGURO,
          pdfParaConferir: { ...IGUAL, versao: 'v2' },
        })
        .mockResolvedValue(CONFERIDO);
      const w = await abrir(SEGURO_DE_OUTRO, { conferirPdf });

      await clicar(w, daCarteira('pdf-certo'));
      await confirmar(w);

      expect(w.get(AVISO).attributes('data-caso')).toBe('igual');
      expect(document.activeElement).toBe(w.get(`${AVISO} h3`).element);
      expect(avisoVivo(w)).toBe('');

      await clicar(w, daCarteira('gaveta-acao'));

      expect(conferirPdf).toHaveBeenLastCalledWith(7, {
        usar: 'pdf',
        versao: 'v2',
      });
    });
  });

  describe('o PDF é da renovação', () => {
    const COM_RENOVACAO = { ...SEGURO, pdfParaConferir: RENOVACAO };
    const NOVA = { ...CONFERIDO, id: 57 };

    it('pergunta, guarda e pede para abrir a apólice nova, sem "Desfazer"', async () => {
      const conferirPdf = vi.fn().mockResolvedValue(NOVA);
      const seguro = vi.fn(async id => (id === 57 ? NOVA : COM_RENOVACAO));
      const w = await abrir(COM_RENOVACAO, { conferirPdf, seguro });

      expect(azul(w).text()).toBe('Guardar a apólice nova');
      await clicar(w, daCarteira('gaveta-acao'));
      expect(conferirPdf).not.toHaveBeenCalled();
      await confirmar(w);

      expect(conferirPdf).toHaveBeenCalledWith(7, {
        usar: 'apolice_nova',
        versao: 'v1',
      });
      expect(w.emitted('abrirSeguro')).toEqual([[57]]);

      await w.setProps({ apoliceId: 57 });
      await assentar();

      expect(avisoVivo(w)).toContain('Apólice nova guardada.');
      expect(w.find(daCarteira('desfazer')).exists()).toBe(false);
      expect(document.activeElement).toBe(w.get('[data-view-title]').element);
    });

    const semPermissao = async props => {
      const conferirPdf = vi
        .fn()
        .mockRejectedValue(
          Object.assign(new Error('401'), { name: SEM_ACESSO })
        );
      const w = await abrir(COM_RENOVACAO, { conferirPdf }, props);
      await clicar(w, daCarteira('gaveta-acao'));
      await confirmar(w);
      return w;
    };
    const SEM_PERMISSAO =
      'Você não tem permissão para mexer na renovação deste seguro.';

    it('quem não pode fechar o card lê que não tem permissão', async () => {
      const w = await semPermissao({ naFila: true });

      expect(textoDe(w, daCarteira('alerta-da-gaveta'))).toContain(
        SEM_PERMISSAO
      );
      expect(azul(w).text()).toBe('Guardar a apólice nova');
      expect(w.emitted('abrirSeguro')).toBeUndefined();
    });

    it('sem permissão e com outro na fila, a frase fica e o azul segue para ele', async () => {
      const w = await semPermissao({ naFila: true, temProximo: true });

      expect(textoDe(w, daCarteira('alerta-da-gaveta'))).toContain(
        SEM_PERMISSAO
      );
      expect(w.find(AVISO).exists()).toBe(true);
      expect(azul(w).text()).toBe('Conferir o próximo');
      await clicar(w, daCarteira('gaveta-acao'));
      expect(w.emitted('conferirProximo')).toHaveLength(1);

      // No próximo, o azul volta a guardar.
      await w.setProps({ apoliceId: 8 });
      await assentar();
      expect(azul(w).text()).toBe('Guardar a apólice nova');
      expect(temAlerta(w)).toBe(false);
    });
  });

  it('na fila, "Conferir o próximo" avisa quem abriu a gaveta', async () => {
    const w = await abrir(CONFERIDO, {}, { naFila: true, temProximo: true });

    expect(azul(w).text()).toBe('Conferir o próximo');
    await clicar(w, daCarteira('gaveta-acao'));

    expect(w.emitted('conferirProximo')).toHaveLength(1);
  });
});

describe('o que mudou, ao trocar o PDF', () => {
  it('cada campo mostra o cadastro e o PDF, com o que difere marcado, e o seu interruptor', async () => {
    const w = mount(OQueMudou, {
      attachTo: document.body,
      props: { mudancas: IGUAL.mudancas, escolhidos: ['numero'] },
    });
    const numero = w.get('[data-mudanca="numero"]');
    const comeca = w.get('[data-mudanca="comeca"]');
    const interruptor = numero.get('[role="switch"]');

    expect(numero.get('[data-valor="cadastro"]').text()).toBe('0531.448-1');
    expect(numero.get('[data-valor="pdf"]').text()).toBe('0531.484-1');
    expect(numero.get('mark').text()).toBe('84');
    expect(comeca.get('[data-valor="cadastro"]').text()).toBe('Em branco');
    expect(interruptor.attributes('aria-checked')).toBe('true');
    expect(
      interruptor
        .attributes('aria-labelledby')
        .split(' ')
        .map(id => document.getElementById(id).textContent.trim())
    ).toEqual(['Número da apólice', 'Usar o que está no PDF']);

    await comeca.get('[role="switch"]').trigger('click');
    expect(w.emitted('trocar')).toEqual([['comeca']]);
    w.unmount();
  });
});

describe('o diálogo de trocar o PDF', () => {
  const mudanca = (campo, antes, noPdf, extra = {}) => ({
    campo,
    antes,
    noPdf,
    corrigidoAMao: false,
    confira: false,
    usar: true,
    ...extra,
  });
  const NUMERO = mudanca('numero', '0531.448-1', '0531.484-1');
  let aberto;
  const comparar = async leitura => {
    const fonte = {
      resumo: vi.fn().mockResolvedValue({ leituraDePdf: true }),
      lerPdf: vi.fn().mockResolvedValue({ leituraId: 3, ...leitura }),
      guardarPdfLido: vi.fn().mockResolvedValue(CONFERIDO),
    };
    const w = mount(DialogoAnexarPdf, {
      attachTo: document.body,
      props: { fonte },
    });
    aberto = w;
    w.vm.abrir({ ...SEGURO, temPdf: false });
    await assentar();
    w.findComponent({ name: 'SoltarPdf' }).vm.$emit('arquivo', {
      name: 'apolice.pdf',
      size: 10,
    });
    await assentar();
    return { w, fonte };
  };
  const botoes = w =>
    w
      .get(daCarteira('rodape-do-dialogo'))
      .findAll('button')
      .map(botao => botao.text());

  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
  });
  afterEach(() => {
    vi.useRealTimers();
    aberto.unmount();
  });

  it('sem nada escolhido, só "Manter"; escolher um campo traz "Guardar", sem mexer no foco', async () => {
    const { w, fonte } = await comparar({
      outraApolice: false,
      mudancas: [NUMERO],
    });
    const interruptor = w.get('[role="switch"]');
    interruptor.element.focus();
    expect(botoes(w)).toEqual(['Guardar', 'Manter o cadastro como está']);

    await interruptor.trigger('click');
    expect(botoes(w)).toEqual(['Manter o cadastro como está']);
    expect(document.activeElement).toBe(interruptor.element);

    await interruptor.trigger('click');
    expect(botoes(w)).toEqual(['Guardar', 'Manter o cadastro como está']);
    expect(document.activeElement).toBe(interruptor.element);

    await w.get(daCarteira('guardar-o-que-mudou')).trigger('click');
    expect(fonte.guardarPdfLido).toHaveBeenCalledWith(7, 3, ['numero']);
  });

  it('tem um título só, que recebe o foco e dá nome ao diálogo, e o X fecha', async () => {
    const { w } = await comparar({ outraApolice: false, mudancas: [NUMERO] });
    const titulo = w.get('h3');

    expect(w.findAll('h3')).toHaveLength(1);
    expect(titulo.text()).toBe('O PDF está diferente do cadastro');
    expect(document.activeElement).toBe(titulo.element);
    expect(
      w.getComponent({ name: 'DialogoFalso' }).vm.$attrs['labelled-by']
    ).toBe(titulo.attributes('id'));

    const fechar = w.get(daCarteira('fechar-dialogo'));
    expect(fechar.attributes('aria-label')).toBe('Fechar');
    await fechar.trigger('click');
    expect(w.find(daCarteira('guardar-pdf')).exists()).toBe(false);
  });

  it('com a seguradora diferente, avisa disso; só com o número, a frase de sempre', async () => {
    const outra = await comparar({
      outraApolice: true,
      mudancas: [
        mudanca('seguradora', 'Seguradora Exemplo', 'Seguradora Aurora', {
          usar: false,
        }),
      ],
    });
    expect(textoDe(outra.w, daCarteira('outra-apolice'))).toBe(
      'A seguradora no PDF é outra. Confira antes de guardar.'
    );
    expect(botoes(outra.w)).toEqual(['Manter o cadastro como está']);
    outra.w.unmount();

    const soONumero = await comparar({
      outraApolice: true,
      mudancas: [
        mudanca('seguradora', 'Itaú Exemplo', 'ITAU EXEMPLO', { usar: false }),
        { ...NUMERO, usar: false },
      ],
    });
    expect(textoDe(soONumero.w, daCarteira('outra-apolice'))).toContain(
      'O número da apólice no PDF é outro.'
    );
  });
});

describe('a fila de "Conferir"', () => {
  const PENDE = id => ({ id, pdfParaConferir: IGUAL });
  const comLista = (itens, grupo = 'todos') => {
    const lista = {
      itens: ref(itens),
      grupo: ref(grupo),
      erro: ref(false),
      temMais: ref(false),
      atualizar: vi.fn(),
      mostrarMais: vi.fn(),
      mudarConsulta: vi.fn(async consulta => {
        lista.grupo.value = consulta.grupo;
      }),
    };
    const apolice = ref(null);
    const abrir = id => {
      apolice.value = id;
    };
    const fechar = () => {
      apolice.value = null;
    };
    return {
      lista,
      apolice,
      ...useFilaDePdfs({ lista, abrir, fechar }),
    };
  };
  // Como a lista relida depois do toque: o seguro resolvido sai dela.
  const resolver = async ({ lista }, id) => {
    lista.itens.value = lista.itens.value.filter(item => item.id !== id);
    await nextTick();
  };

  it('perto do fim da página, traz a seguinte, e quem ficou sem resolver não volta', async () => {
    const fila = comLista([PENDE(1), PENDE(2), PENDE(3)]);
    fila.lista.temMais.value = true;
    fila.lista.mostrarMais.mockImplementation(() => {
      fila.lista.itens.value = [...fila.lista.itens.value, PENDE(4)];
      fila.lista.temMais.value = false;
    });

    await fila.conferir();
    expect(fila.lista.mostrarMais).not.toHaveBeenCalled();

    const vistos = [fila.apolice.value];
    const andar = async () => {
      fila.conferirProximo();
      await flushPromises();
      vistos.push(fila.apolice.value);
      if (fila.temProximo.value) await andar();
    };
    await andar();
    expect(vistos).toEqual([1, 2, 3, 4]);
    expect(fila.lista.mostrarMais).toHaveBeenCalledTimes(1);
  });

  it('a página seguinte espera a lista relida depois do toque', async () => {
    const fila = comLista([PENDE(1), PENDE(2), PENDE(3)]);
    fila.lista.temMais.value = true;
    let relida;
    fila.lista.atualizar.mockImplementation(
      () =>
        new Promise(pronto => {
          relida = pronto;
        })
    );

    await fila.conferir();
    fila.atualizar();
    fila.conferirProximo();
    await flushPromises();
    expect(fila.lista.mostrarMais).not.toHaveBeenCalled();

    // O 1 saiu, e o 4 subiu para a página que já estava à vista.
    fila.lista.itens.value = [PENDE(2), PENDE(3), PENDE(4)];
    fila.lista.temMais.value = false;
    relida();
    await flushPromises();
    expect(fila.lista.mostrarMais).not.toHaveBeenCalled();
    fila.conferirProximo();
    fila.conferirProximo();
    expect(fila.apolice.value).toBe(4);
  });

  it('"Mostrar mais" também espera a lista que está sendo relida', async () => {
    const fila = comLista([PENDE(1), PENDE(2)]);
    let relida;
    fila.lista.atualizar.mockImplementation(
      () =>
        new Promise(pronto => {
          relida = pronto;
        })
    );

    fila.atualizar();
    fila.mostrarMais();
    await flushPromises();
    expect(fila.lista.mostrarMais).not.toHaveBeenCalled();

    relida();
    await flushPromises();
    expect(fila.lista.mostrarMais).toHaveBeenCalledTimes(1);
  });

  it('resolver enquanto a página seguinte chega relê a lista depois dela', async () => {
    const fila = comLista([PENDE(1), PENDE(2)]);
    fila.lista.temMais.value = true;
    let chegou;
    fila.lista.mostrarMais.mockImplementation(
      () =>
        new Promise(pronto => {
          chegou = pronto;
        })
    );

    await fila.conferir();
    await flushPromises();
    expect(fila.lista.mostrarMais).toHaveBeenCalledTimes(1);

    fila.atualizar();
    await flushPromises();
    expect(fila.lista.atualizar).not.toHaveBeenCalled();

    chegou();
    await flushPromises();
    expect(fila.lista.atualizar).toHaveBeenCalledTimes(1);
  });

  it('"Conferir" limpa a busca, abre o primeiro e anda até o último', async () => {
    const fila = comLista([PENDE(1), PENDE(2), PENDE(3)]);

    await fila.conferir();
    expect(fila.lista.mudarConsulta).toHaveBeenCalledWith(
      expect.objectContaining({ grupo: 'pdf_para_conferir', busca: '' })
    );
    expect(fila.apolice.value).toBe(1);

    await resolver(fila, 1);
    fila.conferirProximo();
    expect(fila.apolice.value).toBe(2);
    await resolver(fila, 2);
    fila.conferirProximo();
    expect(fila.apolice.value).toBe(3);
    await resolver(fila, 3);

    expect(fila.temProximo.value).toBe(false);
  });

  it('quem começa do meio segue para baixo e depois volta ao começo', async () => {
    const fila = comLista([PENDE(1), PENDE(2), PENDE(3)], 'pdf_para_conferir');

    fila.abrirDaLinha(2);
    await resolver(fila, 2);
    fila.conferirProximo();
    expect(fila.apolice.value).toBe(3);
    await resolver(fila, 3);
    fila.conferirProximo();
    expect(fila.apolice.value).toBe(1);
  });

  // Abre os que faltam, sem resolver nenhum, e devolve a ordem.
  const andar = fila => {
    const ordem = [fila.apolice.value];
    while (fila.temProximo.value && ordem.length < 10) {
      fila.conferirProximo();
      ordem.push(fila.apolice.value);
    }
    return ordem;
  };

  it('a fila acaba: duas renovações sem permissão são oferecidas uma vez só', async () => {
    const fila = comLista([PENDE(1), PENDE(2)]);

    await fila.conferir();

    expect(andar(fila)).toEqual([1, 2]);
    // "Conferir" de novo começa outra passada.
    await fila.conferir();
    expect(andar(fila)).toEqual([1, 2]);
  });

  it('o PDF errado do começo não volta quando os outros são resolvidos', async () => {
    const fila = comLista([PENDE(1), PENDE(2), PENDE(3)]);

    await fila.conferir();
    fila.conferirProximo();
    expect(fila.apolice.value).toBe(2);
    await resolver(fila, 2);
    fila.conferirProximo();
    expect(fila.apolice.value).toBe(3);
    await resolver(fila, 3);

    expect(fila.temProximo.value).toBe(false);
  });

  it('pela linha do meio, primeiro os de baixo e depois os de cima, com a lista relendo no caminho', async () => {
    const itens = [1, 2, 3, 4, 5].map(PENDE);
    const fila = comLista(itens, 'pdf_para_conferir');

    fila.abrirDaLinha(3);
    expect(andar(fila)).toEqual([3, 4, 5, 1, 2]);

    // O 3 sai da lista só depois de o 4 abrir: o 5 não é pulado.
    fila.abrirDaLinha(3);
    fila.conferirProximo();
    await resolver(fila, 3);
    await resolver(fila, 4);
    expect(andar(fila)).toEqual([4, 5, 1, 2]);
  });

  it('por outro grupo não há fila, e fechar sai dela', async () => {
    const fila = comLista([PENDE(1), PENDE(2)]);

    fila.abrirDaLinha(1);
    expect(fila.naFila.value).toBe(false);

    await fila.conferir();
    expect(fila.naFila.value).toBe(true);
    fila.fechar();
    expect(fila.naFila.value).toBe(false);
  });

  it('a apólice nova não tira ninguém da fila, e a que renovou não volta', async () => {
    const fila = comLista([PENDE(1), PENDE(2)]);

    await fila.conferir();
    fila.abrirApoliceNova(51);

    expect(fila.naFila.value).toBe(true);
    fila.conferirProximo();
    expect(fila.apolice.value).toBe(2);
  });

  it('se outra pessoa já resolveu tudo, relê o topo e não abre nada', async () => {
    const fila = comLista([]);

    await fila.conferir();

    expect(fila.lista.atualizar).toHaveBeenCalledTimes(1);
    expect(fila.apolice.value).toBeNull();
  });
});

describe('na lista e na fonte', () => {
  it('a linha ganha o selo, menos dentro do grupo', () => {
    const selo = props =>
      mount(LinhaDeSeguro, {
        props: { seguro: SEGURO, agora: AGORA, ...props },
      }).find(daCarteira('selo-pdf-para-conferir'));

    expect(selo().text()).toBe('PDF para conferir');
    expect(selo({ dizPdfParaConferir: false }).exists()).toBe(false);
    expect(selo({ seguro: CONFERIDO }).exists()).toBe(false);
  });

  it('a linha da ficha ganha o mesmo selo, só quando há o que conferir', () => {
    const selo = seguro =>
      mount(LinhaDoSeguroNaFicha, { props: { seguro, agora: AGORA } }).find(
        daCarteira('selo-pdf-para-conferir')
      );

    expect(selo(SEGURO).text()).toBe('PDF para conferir');
    expect(selo(CONFERIDO).exists()).toBe(false);
  });

  it('traduz as datas do aviso como as do seguro', async () => {
    SegurosAPI.seguro.mockResolvedValue({
      data: {
        ...SEGURO,
        comeca: null,
        termina: '2027-03-10',
        pdfParaConferir: {
          ...IGUAL,
          mudancas: [
            { campo: 'numero', antes: '1', noPdf: '2' },
            { campo: 'comeca', antes: null, noPdf: '2026-08-10' },
          ],
        },
      },
    });

    const { pdfParaConferir } = await carteiraFonteReal().seguro(7);

    expect(pdfParaConferir.versao).toBe('v1');
    expect(pdfParaConferir.mudancas).toEqual([
      { campo: 'numero', antes: '1', noPdf: '2' },
      { campo: 'comeca', antes: null, noPdf: aoMeioDia(2026, 8, 10) },
    ]);
  });
});
