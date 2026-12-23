import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import OpcaoDoSeguro from '../../components/seguro/OpcaoDoSeguro.vue';
import FaltaUmPasso from '../../components/seguro/FaltaUmPasso.vue';
import AvisoCanalSemSeguro from '../../components/seguro/AvisoCanalSemSeguro.vue';
import { FALTA, canalSemSeguro, oQueFalta } from '../../utils/seguroDoCliente';

withFullI18n('pt_BR');

const OFICIAL = { id: 5, nome: 'WhatsApp da corretora' };
const PRONTO = {
  ligado: true,
  tem_seguros: true,
  oficiais: [OFICIAL],
  do_celular: false,
  atende_no: OFICIAL,
};

describe('oQueFalta', () => {
  it('desligada ou pronta, nada falta', () => {
    expect(oQueFalta(null)).toBe('');
    expect(oQueFalta({ ...PRONTO, ligado: false, tem_seguros: false })).toBe(
      ''
    );
    expect(oQueFalta(PRONTO)).toBe('');
  });

  it('um passo por vez: primeiro os seguros, depois o WhatsApp oficial', () => {
    const nada = {
      ...PRONTO,
      tem_seguros: false,
      oficiais: [],
      atende_no: null,
    };
    expect(oQueFalta(nada)).toBe(FALTA.SEGUROS);
    expect(oQueFalta({ ...nada, tem_seguros: true })).toBe(FALTA.CONECTAR);
    expect(oQueFalta({ ...PRONTO, atende_no: null })).toBe(FALTA.CANAL);
  });
});

describe('canalSemSeguro', () => {
  const canais = [
    { inbox_id: 5, name: 'WhatsApp da corretora' },
    { inbox_id: 6, name: 'Chat do site' },
  ];

  it('só fala do canal que não é o oficial, com a opção ligada', () => {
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

  it('desligada: diz que ainda não faz, e o interruptor pede para ligar', async () => {
    const tela = montar({ ...PRONTO, ligado: false }, { cartao: true });
    expect(frase(tela)).toBe(
      'Clara ainda não faz isso. Ative para ter respostas com base no seguro de cada cliente.'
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
    const doCelular = {
      ...PRONTO,
      oficiais: [],
      atende_no: null,
      do_celular: true,
    };
    expect(frase(montar(doCelular, cartao))).toBe(
      'Depois de começar, falta conectar o WhatsApp oficial. O que você usa hoje é o do celular.'
    );
  });

  it('na página, pronta: diz onde funciona e o Testar manda a pergunta', async () => {
    const tela = montar(PRONTO);
    expect(frase(tela)).toBe('Ligado no WhatsApp da corretora.');
    await tela.get('[data-testar-seguro]').trigger('click');
    expect(tela.emitted('testar')).toEqual([['Meu seguro cobre vidro?']]);
  });

  it('na página, com algo faltando: um passo e um botão', async () => {
    const tela = montar(
      { ...PRONTO, atende_no: null },
      { canal: OFICIAL.nome }
    );
    expect(frase(tela)).toBe('Ainda não está funcionando.');
    expect(tela.get('[data-passo] p').text()).toBe(
      'Falta colocar Clara no WhatsApp oficial.'
    );
    expect(tela.get('[data-resolver]').text()).toBe(
      'Colocar no WhatsApp da corretora'
    );
    expect(tela.find('[data-testar-seguro]').exists()).toBe(false);
    await tela.get('[data-resolver]').trigger('click');
    expect(tela.emitted('resolver')).toHaveLength(1);

    const varios = montar({ ...PRONTO, atende_no: null });
    expect(varios.get('[data-resolver]').text()).toBe('Escolher o canal');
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
      props: { nome: 'Clara', falta: FALTA.CONECTAR, doCelular: true },
    });
    expect(tela.text()).toContain(
      'O que você usa hoje é o do celular. Conecte o WhatsApp oficial: é só por ele que Clara responde sobre seguro.'
    );
    expect(tela.get('[data-resolver]').text()).toBe(
      'Conectar o WhatsApp oficial'
    );
    await tela.get('[data-resolver]').trigger('click');
    expect(tela.emitted('resolver')).toHaveLength(1);

    await tela.setProps({ falta: FALTA.SEGUROS });
    expect(tela.text()).toContain('Traga os seguros dos seus clientes.');
  });
});
