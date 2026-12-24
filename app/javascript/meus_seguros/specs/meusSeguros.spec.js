import { config, flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import App from '../App.vue';
import messages from '../i18n';
import { comBarras, paraIso } from '../helpers/datas';

// A página "Meus seguros" (#4145), com o texto de verdade em pt_BR e o servidor de mentira.
config.global.plugins = [];
const PUBLICO = 'Ab3dEf7hJk2m';
const CARRO = {
  id: 1,
  tipo: 'auto',
  seguradora: 'Seguradora Exemplo',
  bem: 'Carro Exemplo',
  situacao: 'vale',
  dias: 200,
  comeca: '2026-01-10',
  termina: '2027-07-13',
  temPdf: true,
  assistencia: [
    { nome: 'Guincho', telefone: '0800 000 0004', principal: true },
  ],
};
const casa = mais => ({ ...CARRO, id: 2, tipo: 'residencial', ...mais });

const responde = (status, corpo) => ({
  ok: status < 400,
  status,
  json: async () => corpo,
});
const pedidos = () =>
  fetch.mock.calls.map(([endereco, { body }]) => [endereco, JSON.parse(body)]);

const abrir = async (whatsapp = '5511900000000') => {
  const w = mount(App, {
    props: { publico: PUBLICO, marca: { nome: 'Corretora Exemplo' }, whatsapp },
    global: {
      plugins: [createI18n({ legacy: false, locale: 'pt_BR', messages })],
    },
  });
  await flushPromises();
  return w;
};

beforeEach(() => {
  vi.stubGlobal('fetch', vi.fn());
  vi.stubGlobal('matchMedia', () => ({
    matches: false,
    addEventListener: vi.fn(),
    removeEventListener: vi.fn(),
  }));
  window.location.hash = '#segredo-do-link';
});
afterEach(() => {
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

describe('a entrada', () => {
  const PERGUNTA = { pergunta: { tipo: 'nascimento', outra: 'cpf' } };

  it('pergunta uma vez, abre sozinha ao completar a data, e o segredo só vai no corpo', async () => {
    fetch
      .mockResolvedValueOnce(responde(401, PERGUNTA))
      .mockResolvedValueOnce(
        responde(200, { nome: 'Marina', seguros: [CARRO] })
      );
    const w = await abrir();
    expect(w.text()).toContain('Que dia você nasceu?');

    await w.get('#resposta').setValue('14031985');
    await flushPromises();

    expect(pedidos()).toEqual([
      [`/meus-seguros/${PUBLICO}/abrir`, { segredo: 'segredo-do-link' }],
      [
        `/meus-seguros/${PUBLICO}/abrir`,
        {
          segredo: 'segredo-do-link',
          resposta: { tipo: 'nascimento', valor: '1985-03-14' },
        },
      ],
    ]);
    expect(w.get('h1').text()).toBe('Seus seguros, Marina');
  });

  it('não bateu: mantém o que foi escrito e dá duas saídas, e trocar a pergunta vale para o próximo erro', async () => {
    fetch.mockResolvedValue(responde(401, PERGUNTA));
    const w = await abrir();
    expect(w.text()).not.toContain('Falar com a corretora');

    await w.get('#resposta').setValue('14031985');
    await flushPromises();
    expect(w.get('#resposta').element.value).toBe('14/03/1985');
    expect(w.get('#recado').text()).toBe('Não bateu. Confira a data.');
    expect(w.text()).toContain('Falar com a corretora');

    const trocar = w
      .findAll('button')
      .find(b => b.text() === 'Responder com o CPF');
    await trocar.trigger('click');
    await flushPromises();
    await w.get('#resposta').setValue('1002');
    await flushPromises();
    expect(pedidos().at(-1)[1].resposta).toEqual({
      tipo: 'cpf',
      valor: '1002',
    });
    expect(w.text()).toContain('Quais são os 4 primeiros números do seu CPF?');
  });

  it('depois de muitos erros, leva à corretora', async () => {
    fetch.mockResolvedValue(responde(401, { ...PERGUNTA, pausa: true }));
    const w = await abrir();
    expect(w.text()).toContain('A corretora ajuda você a abrir');
    expect(w.get('a').attributes('href')).toContain(
      'https://wa.me/5511900000000'
    );
  });

  it('o CNPJ aceita letras', async () => {
    fetch.mockResolvedValue(responde(401, { pergunta: { tipo: 'cnpj' } }));
    const w = await abrir();
    await w.get('#resposta').setValue('12.ab');
    await flushPromises();
    expect(pedidos().at(-1)[1].resposta).toEqual({
      tipo: 'cnpj',
      valor: '12AB',
    });
  });

  it('o ano com 2 números diz o que falta', async () => {
    fetch.mockResolvedValue(responde(401, PERGUNTA));
    const w = await abrir();
    await w.get('#resposta').setValue('140385');
    await w.get('form').trigger('submit');
    expect(w.get('#recado').text()).toBe('Escreva o ano com 4 números.');
    expect(fetch).toHaveBeenCalledTimes(1);
  });
});

describe('os seguros', () => {
  const comSeguros = async (seguros, whatsapp) => {
    fetch.mockResolvedValue(responde(200, { nome: 'Marina', seguros }));
    return abrir(whatsapp);
  };

  it('mostra até quando vale, liga para a assistência e abre a apólice', async () => {
    const w = await comSeguros([CARRO]);
    expect(w.text()).toContain('Vale até 13 de julho de 2027');
    expect(w.get('[data-assistencia]').attributes('href')).toBe(
      'tel:08000000004'
    );
    expect(w.get('[data-pdf]').attributes('href')).toBe(
      `/meus-seguros/${PUBLICO}/pdf/1`
    );
    expect(w.find('[data-selo]').exists()).toBe(false);
  });

  it('a apólice que ainda está sendo lida aparece sozinha quando fica pronta', async () => {
    vi.useFakeTimers();
    const lendo = { ...CARRO, temPdf: false, lendo: true, assistencia: [] };
    fetch
      .mockResolvedValueOnce(
        responde(200, { nome: 'Marina', seguros: [lendo] })
      )
      .mockResolvedValueOnce(responde(502, null))
      .mockResolvedValue(responde(200, { nome: 'Marina', seguros: [CARRO] }));
    const w = await abrir();
    expect(w.text()).toContain('Pedir a apólice');

    await vi.advanceTimersByTimeAsync(15000);
    expect(w.text()).toContain('Pedir a apólice');
    await vi.advanceTimersByTimeAsync(15000);
    expect(w.text()).toContain('Ver a apólice');
    await vi.advanceTimersByTimeAsync(60000);
    expect(fetch).toHaveBeenCalledTimes(3);
  });

  it('sem sinal enquanto a apólice é lida: volta a procurar quando ele volta', async () => {
    vi.useFakeTimers();
    const lendo = { ...CARRO, temPdf: false, lendo: true };
    fetch.mockResolvedValueOnce(responde(200, { nome: '', seguros: [lendo] }));
    fetch.mockRejectedValue(new TypeError('Failed to fetch'));
    const w = await abrir();
    await vi.advanceTimersByTimeAsync(15 * 60 * 1000);
    fetch.mockResolvedValue(responde(200, { nome: '', seguros: [CARRO] }));
    window.dispatchEvent(new Event('online'));
    await vi.advanceTimersByTimeAsync(15000);
    expect(w.text()).toContain('Ver a apólice');
  });

  it('com DDD, liga com o +55, que completa de qualquer cidade', async () => {
    const w = await comSeguros([
      {
        ...CARRO,
        assistencia: ['(11) 3000-0004', '+55 11 3000-0005', '4004-0001'].map(
          telefone => ({ nome: 'Guincho', telefone, principal: false })
        ),
      },
    ]);
    expect(
      w.findAll('[data-telefone]').map(item => item.attributes('href'))
    ).toEqual(['tel:+551130000004', 'tel:+551130000005', 'tel:40040001']);
  });

  it('sem telefone nem apólice, pede à corretora; perto do fim, oferece renovar', async () => {
    const w = await comSeguros([
      casa({ assistencia: [], temPdf: false, dias: 12 }),
    ]);
    expect(w.text()).toContain('Pedir o telefone da assistência');
    expect(w.text()).toContain('Pedir a apólice');
    expect(w.get('[data-selo]').text()).toBe('Vence em 12 dias');
    expect(w.find('[data-renovar]').exists()).toBe(true);
  });

  it('perto do fim e já renovado: não pede para renovar de novo', async () => {
    const w = await comSeguros([casa({ dias: 12, renovado: true })]);
    expect(w.find('[data-selo]').exists()).toBe(false);
    expect(w.find('[data-renovar]').exists()).toBe(false);
  });

  it('o que venceu só oferece renovar', async () => {
    const w = await comSeguros([
      casa({ situacao: 'venceu', dias: -20, termina: '2026-12-04' }),
    ]);
    expect(w.text()).toContain('Venceu em 4 de dezembro de 2026');
    expect(w.find('[data-renovar]').exists()).toBe(true);
    expect(w.find('[data-assistencia]').exists()).toBe(false);
  });

  it('sem saber qual é o socorro principal, mostra todos com o próprio nome e nenhum no botão forte', async () => {
    const w = await comSeguros([
      {
        ...CARRO,
        assistencia: ['Assistência residencial', 'Vidros', 'Guincho'].map(
          (nome, i) => ({
            nome,
            telefone: `0800 000 001${i}`,
            principal: false,
          })
        ),
      },
    ]);
    expect(w.find('[data-assistencia]').exists()).toBe(false);
    expect(w.find('[data-outros-telefones]').exists()).toBe(false);
    expect(w.findAll('[data-telefone]').map(item => item.text())).toEqual([
      'Assistência residencial0800 000 0010',
      'Vidros0800 000 0011',
      'Guincho0800 000 0012',
    ]);
    expect(w.get('[data-escolher]').text()).toBe('Toque no que você precisa:');
    expect(w.text()).not.toContain('Socorro para');
  });

  it('o botão forte diz para que serve; fora do carro e da casa, usa o nome que está na apólice', async () => {
    const w = await comSeguros([
      CARRO,
      casa({}),
      casa({ id: 3, tipo: 'empresarial' }),
    ]);
    expect(
      w.findAll('[data-assistencia] .font-semibold').map(item => item.text())
    ).toEqual(['Socorro para o veículo', 'Assistência da casa', 'Guincho']);
  });

  it('o que ainda não começou só mostra a apólice', async () => {
    const w = await comSeguros([
      { ...CARRO, situacao: 'vai_valer', comeca: '2027-01-05' },
    ]);
    expect(w.text()).toContain('Começa em 5 de janeiro de 2027');
    expect(w.text()).not.toContain('0800');
    expect(w.find('[data-pdf]').exists()).toBe(true);
  });

  it('dois telefones ficam à vista; três recolhem', async () => {
    const telefones = ['Vidros', 'Chaveiro'].map((nome, i) => ({
      nome,
      telefone: `0800 000 001${i}`,
    }));
    const w = await comSeguros([
      casa({ assistencia: [...CARRO.assistencia, telefones[0]] }),
      casa({ id: 3, assistencia: [...CARRO.assistencia, ...telefones] }),
    ]);
    const [dois, tres] = w.findAll('[data-seguro]');
    expect(w.find('[data-escolher]').exists()).toBe(false);
    expect(dois.text()).toContain('Vidros');
    expect(tres.text()).not.toContain('Vidros');
    await tres.get('[data-outros-telefones]').trigger('click');
    expect(tres.text()).toContain('Chaveiro');
  });

  it('nenhum para mostrar: não diz que ela está sem seguro, e há um botão só', async () => {
    const w = await comSeguros([]);
    expect(w.text()).toContain('Nenhum seguro para mostrar aqui');
    expect(w.findAll('a')).toHaveLength(1);
  });
});

describe('o link que não abre', () => {
  it('vencido: o toque pede o código e abre o WhatsApp com a mensagem pronta', async () => {
    const location = { hash: '#segredo-do-link', href: '' };
    vi.stubGlobal('location', location);
    fetch
      .mockResolvedValueOnce(responde(410, { linkNovo: true }))
      .mockResolvedValueOnce(responde(200, { codigo: 'MS-0123456789' }));
    const w = await abrir();
    await w.get('[data-recado] button').trigger('click');
    await flushPromises();
    expect(pedidos()[1][0]).toBe(`/meus-seguros/${PUBLICO}/link_novo`);
    expect(decodeURIComponent(location.href)).toBe(
      'https://wa.me/5511900000000?text=Quero ver meus seguros. Código: MS-0123456789'
    );
  });

  it('cancelado, ou sem o segredo: pede à corretora, sem mostrar nada', async () => {
    fetch.mockResolvedValue(responde(410, { linkNovo: false }));
    expect((await abrir()).text()).toContain('Peça um link novo');
    fetch.mockClear();
    window.location.hash = '';
    expect((await abrir()).text()).toContain('Peça um link novo');
    expect(fetch).not.toHaveBeenCalled();
  });

  it('sem WhatsApp na conta, diz para responder à mensagem', async () => {
    fetch.mockResolvedValue(responde(410, { linkNovo: true }));
    const w = await abrir('');
    expect(w.text()).toContain(
      'Responda à mensagem em que você recebeu este link.'
    );
  });
});

describe('falhas', () => {
  it('insiste sozinha, e abre sem a pessoa perceber', async () => {
    vi.useFakeTimers();
    fetch
      .mockResolvedValueOnce(responde(502, null))
      .mockResolvedValueOnce(
        responde(200, { nome: 'Marina', seguros: [CARRO] })
      );
    const w = await abrir();
    expect(w.find('[data-abrindo]').exists()).toBe(true);
    await vi.advanceTimersByTimeAsync(1000);
    expect(w.text()).toContain('Seus seguros, Marina');
  });

  it('com internet, diz que não abriu; sem internet, abre quando o sinal volta', async () => {
    vi.useFakeTimers();
    fetch.mockRejectedValue(new TypeError('Failed to fetch'));
    const rede = vi.spyOn(window.navigator, 'onLine', 'get');
    rede.mockReturnValue(true);
    const comRede = await abrir();
    await vi.advanceTimersByTimeAsync(4000);
    expect(comRede.text()).toContain('Não abriu agora');

    rede.mockReturnValue(false);
    const semRede = await abrir();
    await vi.advanceTimersByTimeAsync(4000);
    expect(semRede.text()).toContain('Sem internet agora');
    fetch.mockResolvedValue(responde(200, { nome: '', seguros: [CARRO] }));
    window.dispatchEvent(new Event('online'));
    await vi.advanceTimersByTimeAsync(10);
    expect(semRede.get('h1').text()).toBe('Seus seguros');
    rede.mockRestore();
  });
});

describe('a data', () => {
  it('ganha barras ao digitar e só vale quando existe', () => {
    expect(comBarras('140319')).toBe('14/03/19');
    expect(paraIso('14031985')).toBe('1985-03-14');
    expect(paraIso('31021985')).toBeNull();
    expect(paraIso('14032999')).toBeNull();
  });
});
