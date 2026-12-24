import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import OpcaoDoSeguro from '../../components/seguro/OpcaoDoSeguro.vue';
import FaltaUmPasso from '../../components/seguro/FaltaUmPasso.vue';
import AvisoCanalSemSeguro from '../../components/seguro/AvisoCanalSemSeguro.vue';
import {
  FALTA,
  canalSemSeguro,
  comOndeAtende,
  preferidos,
  oQueFalta,
} from '../../utils/seguroDoCliente';

withFullI18n('pt_BR');

const WHATS = { id: 5, nome: 'WhatsApp da corretora', canal: 'whatsapp' };
const INSTA = { id: 8, nome: 'Instagram da Corretora', canal: 'instagram' };
const SITE = { id: 9, nome: 'Chat do site', canal: 'site' };
const PRONTO = {
  ligado: true,
  tem_seguros: true,
  canais: [WHATS],
  funciona_em: [WHATS],
  atende_no: WHATS,
};

describe('oQueFalta', () => {
  it('desligada ou pronta, nada falta', () => {
    expect(oQueFalta(null)).toBe('');
    expect(oQueFalta({ ...PRONTO, ligado: false, tem_seguros: false })).toBe(
      ''
    );
    expect(oQueFalta(PRONTO)).toBe('');
  });

  it('para colocar o agente, o WhatsApp vem primeiro; sem ele, os outros', () => {
    expect(preferidos([INSTA, WHATS])).toEqual([WHATS]);
    expect(preferidos([INSTA, SITE])).toEqual([INSTA, SITE]);
  });

  it('um passo por vez: primeiro os seguros, depois o canal', () => {
    const nada = {
      ...PRONTO,
      tem_seguros: false,
      canais: [],
      atende_no: null,
    };
    expect(oQueFalta(nada)).toBe(FALTA.SEGUROS);
    expect(oQueFalta({ ...nada, tem_seguros: true })).toBe(FALTA.CONECTAR);
    expect(oQueFalta({ ...PRONTO, atende_no: null })).toBe(FALTA.CANAL);
    expect(oQueFalta({ ...PRONTO, desconectado: true })).toBe(FALTA.RECONECTAR);
  });

  it('atendendo em dois WhatsApp, vale o conectado', () => {
    const OUTRO = { id: 8, nome: 'Filial' };
    const lido = { atende_em: [WHATS, OUTRO] };
    expect(comOndeAtende(lido, ({ id }) => id === 8)).toMatchObject({
      atende_no: OUTRO,
      desconectado: false,
    });
    expect(comOndeAtende(lido, () => false)).toMatchObject({
      atende_no: WHATS,
      desconectado: true,
    });
    expect(comOndeAtende({ atende_em: [] }, () => true)).toMatchObject({
      atende_no: null,
      desconectado: false,
    });
  });
});

describe('canalSemSeguro', () => {
  const canais = [
    { inbox_id: 5, name: 'WhatsApp da corretora' },
    { inbox_id: 6, name: 'Chat do site' },
  ];

  it('só fala do canal em que ela não funciona, com a opção ligada', () => {
    const nosDois = { ...PRONTO, canais: [WHATS, { ...SITE, id: 6 }] };
    expect(canalSemSeguro(nosDois, canais, 6)).toBe('');
    expect(canalSemSeguro(PRONTO, canais, 6)).toBe('Chat do site');
    expect(canalSemSeguro(PRONTO, canais, 5)).toBe('');
    expect(canalSemSeguro(PRONTO, canais, null)).toBe('');
    expect(canalSemSeguro({ ...PRONTO, ligado: false }, canais, 6)).toBe('');
    expect(canalSemSeguro(undefined, canais, 6)).toBe('');
  });

  it('a folha diz o nome do canal', () => {
    const aviso = mount(AvisoCanalSemSeguro, {
      props: { nome: 'Clara', seguro: PRONTO, canais, onde: 6 },
    });
    expect(aviso.text()).toBe(
      'No Chat do site, Clara não responde sobre o seguro do cliente.'
    );
  });
});

describe('OpcaoDoSeguro', () => {
  const montar = (seguro, props = {}) =>
    mount(OpcaoDoSeguro, {
      props: { nome: 'Clara', seguro, falta: oQueFalta(seguro), ...props },
    });
  const frase = tela => tela.get('[data-frase]').text();

  it('desligada: diz o que ela faz, e o interruptor pede para ligar', async () => {
    const tela = montar({ ...PRONTO, ligado: false }, { cartao: true });
    expect(frase(tela)).toBe(
      'Clara confirma quem é o cliente e responde com base no seguro dele.'
    );
    const interruptor = tela.get('[role="switch"]');
    expect(interruptor.attributes('aria-checked')).toBe('false');
    await interruptor.trigger('click');
    expect(tela.emitted('alternar')).toEqual([[true]]);
  });

  it('ligada na criação: diz o que faz, ou o que falta depois de começar, sem botão', () => {
    const cartao = { cartao: true };
    expect(frase(montar(PRONTO, cartao))).toBe(
      'Clara confirma quem é o cliente e responde com base no seguro dele.'
    );
    // O canal ainda vai ser escolhido no Comece.
    expect(frase(montar({ ...PRONTO, atende_no: null }, cartao))).toBe(
      'Clara confirma quem é o cliente e responde com base no seguro dele.'
    );
    const semSeguros = montar({ ...PRONTO, tem_seguros: false }, cartao);
    expect(frase(semSeguros)).toBe(
      'Depois de começar, falta trazer os seguros dos seus clientes.'
    );
    expect(semSeguros.find('[data-passo]').exists()).toBe(false);
    const semWhatsapp = { ...PRONTO, canais: [], atende_no: null };
    expect(frase(montar(semWhatsapp, cartao))).toBe(
      'Depois de começar, falta conectar o WhatsApp da corretora.'
    );
  });

  it('na página, pronta: diz onde funciona e o Testar manda a pergunta', async () => {
    const tela = montar(PRONTO);
    expect(frase(tela)).toBe('Ligado no WhatsApp da corretora.');
    await tela.get('[data-testar-seguro]').trigger('click');
    expect(tela.emitted('testar')).toEqual([['Meu seguro cobre vidro?']]);
  });

  it('na página, em mais de um canal: os dois nomes, ou se falta algum', () => {
    const em = (funcionam, fora = []) => {
      const atuais = [...funcionam, ...fora].map(({ id, nome }) => ({
        inbox_id: id,
        name: nome,
      }));
      return frase(montar({ ...PRONTO, funciona_em: funcionam }, { atuais }));
    };
    const TELEGRAM = { id: 20, nome: 'Telegram da Corretora' };
    expect(em([WHATS, INSTA])).toBe(
      'Ligado no WhatsApp da corretora e no Instagram da Corretora.'
    );
    const tres = [WHATS, INSTA, SITE];
    expect(em(tres)).toBe('Ligado em todos os canais em que Clara atende.');
    expect(em(tres, [TELEGRAM])).toBe(
      'Ligado em todos os canais, menos no Telegram da Corretora.'
    );
    expect(em(tres, [TELEGRAM, { id: 21, nome: 'SMS' }])).toBe(
      'Ligado em 3 dos 5 canais em que Clara atende.'
    );
  });

  it('na página, atendendo só onde ela não funciona: diz onde', () => {
    const TELEGRAM = { inbox_id: 20, name: 'Telegram da Corretora' };
    const semCanal = { ...PRONTO, funciona_em: [], atende_no: null };
    const tela = montar(semCanal, { atuais: [TELEGRAM] });
    expect(tela.get('[data-passo] p').text()).toBe(
      'No Telegram da Corretora, Clara não responde sobre o seguro do cliente.'
    );
    expect(tela.get('[data-resolver]').text()).toBe('Escolher outro canal');
    const emDois = { atuais: [TELEGRAM, { inbox_id: 21, name: 'SMS' }] };
    expect(montar(semCanal, emDois).get('[data-passo] p').text()).toBe(
      'Nos canais em que atende, Clara não responde sobre o seguro do cliente.'
    );
  });

  it('na página, com algo faltando: um passo e um botão', async () => {
    const tela = montar({ ...PRONTO, atende_no: null }, { canal: WHATS.nome });
    expect(frase(tela)).toBe('Ainda não está funcionando.');
    expect(tela.get('[data-passo] p').text()).toBe(
      'Falta escolher onde Clara atende.'
    );
    expect(tela.get('[data-resolver]').text()).toBe(
      'Colocar no WhatsApp da corretora'
    );
    expect(tela.find('[data-testar-seguro]').exists()).toBe(false);
    await tela.get('[data-resolver]').trigger('click');
    expect(tela.emitted('resolver')).toHaveLength(1);

    const varios = montar({ ...PRONTO, atende_no: null });
    expect(varios.get('[data-resolver]').text()).toBe('Escolher o canal');

    const caiu = montar({ ...PRONTO, desconectado: true });
    expect(frase(caiu)).toBe('Ainda não está funcionando.');
    expect(caiu.get('[data-passo] p').text()).toBe(
      'Falta conectar o WhatsApp da corretora.'
    );
    expect(caiu.get('[data-resolver]').text()).toBe('Conectar o WhatsApp');
    const oInstagram = montar({
      ...PRONTO,
      atende_no: INSTA,
      desconectado: true,
    });
    expect(oInstagram.get('[data-resolver]').text()).toBe('Conectar de novo');
  });

  it('quem não pode dar o passo não vê botão que não abre', () => {
    const tela = montar(
      { ...PRONTO, tem_seguros: false },
      { podeResolver: false }
    );
    expect(frase(tela)).toBe(
      'Ainda não está funcionando. Quem administra a conta resolve.'
    );
    expect(tela.find('[data-passo]').exists()).toBe(false);
    expect(tela.find('[role="switch"]').exists()).toBe(true);
  });

  it('quem só vê lê o estado, sem interruptor nem Testar', () => {
    const soVe = { podeGerenciar: false };
    const desligada = montar({ ...PRONTO, ligado: false }, soVe);
    expect(frase(desligada)).toBe('Desligado.');
    expect(desligada.find('button').exists()).toBe(false);
    const ligada = montar(PRONTO, soVe);
    expect(frase(ligada)).toBe('Ligado no WhatsApp da corretora.');
    expect(ligada.find('button').exists()).toBe(false);
    const faltando = montar({ ...PRONTO, tem_seguros: false }, soVe);
    expect(frase(faltando)).toBe(
      'Ainda não está funcionando. Quem administra a conta resolve.'
    );
    expect(faltando.find('button').exists()).toBe(false);
  });
});

describe('FaltaUmPasso', () => {
  it('diz o passo e leva a ele', async () => {
    const tela = mount(FaltaUmPasso, {
      props: { nome: 'Clara', falta: FALTA.CONECTAR },
    });
    expect(tela.text()).toContain('Conecte o WhatsApp da corretora.');
    expect(tela.get('[data-resolver]').text()).toBe('Conectar o WhatsApp');
    await tela.get('[data-resolver]').trigger('click');
    expect(tela.emitted('resolver')).toHaveLength(1);

    await tela.setProps({ falta: FALTA.RECONECTAR, canal: WHATS });
    expect(tela.text()).toContain('Falta conectar o WhatsApp da corretora.');
    expect(tela.get('[data-resolver]').text()).toBe('Conectar o WhatsApp');
    await tela.setProps({ canal: INSTA });
    expect(tela.get('[data-resolver]').text()).toBe('Conectar de novo');

    await tela.setProps({ falta: FALTA.SEGUROS });
    expect(tela.text()).toContain('Traga os seguros dos seus clientes.');
  });
});
