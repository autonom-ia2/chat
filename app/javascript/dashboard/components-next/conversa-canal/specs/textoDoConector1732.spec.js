/* eslint-disable vue/one-component-per-file */
// #1732: numa caixa WAHA, o conector converte a formatação do app para markdown antes de
// gravar. O que o cliente digitou no celular aparece igual no balão, na citação e na caixa de
// resposta, sem mudar o texto gravado. Aproveita os casos da branch resgate/1732-waha-formato.
import { computed, defineComponent, h } from 'vue';
import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/conversaCanal.json';
import Message from '../../message/Message.vue';
import { MESSAGE_STATUS, MESSAGE_TYPES } from '../../message/constants';
import {
  AGORA,
  gettersDaMontagem,
  montagem,
} from '../../message/specs/montarMensagem';
import { PELES, caixaDoConector, fornecerFuso, fornecerPele } from '../pele';
import CitacaoNaResposta from '../CitacaoNaResposta.vue';
import { formatarWhatsapp } from '../formatacaoWhatsapp';
import {
  FORMATOS,
  formatoDoTexto,
  previaDaCitada,
} from '../useFormatoDoWhatsapp';

vi.mock('vue-router', () => ({ useRoute: () => ({ query: {}, params: {} }) }));

const { INCOMING, OUTGOING } = MESSAGE_TYPES;
const WAHA = 31;
const OFICIAL = 32;
const CAIXAS = {
  [WAHA]: { id: WAHA, channel_type: 'Channel::Api', waha_provider: true },
  [OFICIAL]: { id: OFICIAL, channel_type: 'Channel::Whatsapp' },
};

const doConector = texto => formatarWhatsapp(texto, { conector: true });

describe('texto do conector lido como o app mostra', () => {
  // [o que a pessoa digitou no celular, o que o conector gravou]
  it.each([
    ['*Maria*', '**Maria**'],
    ['*Maria:*\nBom dia, tudo bem?', '**Maria:**\nBom dia, tudo bem?'],
    ['_itálico_', '*itálico*'],
    ['~riscado~', '~~riscado~~'],
    ['a *b* c', 'a **b** c'],
    ['*_os dois_*', '***os dois***'],
    ['*~três~ _juntos_*', '**~~três~~ *juntos***'],
    ['~*a* b~', '~~**a** b~~'],
    ['~_a_~', '~~*a*~~'],
    ['_~a~_', '*~a~*'],
    ['*a _b_ c*', '**a *b* c**'],
    ['_a *b* c_', '*a **b** c*'],
    ['_a *b*_', '*a *b**'],
    ['_*a* b_', '**a* b*'],
    ['*_a_ b*', '***a* b**'],
    ['*a _b_*', '**a *b***'],
    ['(*entre parênteses*)', '(**entre parênteses**)'],
    ['*negrito*, depois', '**negrito**, depois'],
    ['*😀 emoji*', '**😀 emoji**'],
    ['*a* *b* _c_', '**a** **b** *c*'],
    ['_um_ e _dois_', '*um* e *dois*'],
    ['*a!* (_b_)', '**a!** (*b*)'],
    ['*Preço:* ~R$ 100~ _R$ 80_', '**Preço:** ~~R$ 100~~ *R$ 80*'],
    ['*oi *mundo*', '**oi *mundo**'],
    ['*Total* 2 * 3 * 4', '**Total** 2 * 3 * 4'],
    ['*obs: `a*b` fim*', '**obs: `a*b` fim**'],
    ['- *um*\n* _dois_\n1. ~três~', '- **um**\n* *dois*\n1. ~~três~~'],
    ['> *a* _b_', '> **a** *b*'],
    ['*site.com.br*', '**site.com.br**'],
    // O conector protege o endereço e leva junto o marcador colado no fim dele.
    ['*https://x.com/a*', '*https://x.com/a*'],
    ['*veja https://x.com/a_b*', '*veja https://x.com/a_b*'],
    ['*_https://x.com_*', '*_https://x.com_*'],
    ['*veja (https://x.com)*', '*veja (https://x.com)*'],
    ['*oi _ali_ https://x.com*', '*oi *ali* https://x.com*'],
    ['_https://x.com_', '_https://x.com_'],
    ['~https://x.com~', '~https://x.com~'],
    // O que o app não formata, o conector não converte e a tela mostra como texto.
    ['2*3*4', '2*3*4'],
    ['nome_do_arquivo_final', 'nome_do_arquivo_final'],
    ['a* b*', 'a* b*'],
    ['*a\nb*', '*a\nb*'],
    ['*a**', '*a**'],
    ['# 12345 pedido', '# 12345 pedido'],
    ['', ''],
  ])('%j', (digitado, gravado) => {
    expect(doConector(gravado)).toBe(formatarWhatsapp(digitado));
  });

  it('sem a opção, o texto da caixa oficial continua lido como antes', () => {
    expect(formatarWhatsapp('**x** ~~y~~')).toBe('<p>**x** ~~y~~</p>');
  });

  it('negrito e itálico juntos por fora (_*x*_) chegam só como negrito: o conector perde o itálico', () => {
    expect(doConector('**x**')).toBe('<p><strong>x</strong></p>');
  });

  it('o texto de um modelo do conector já em markdown também sai certo', () => {
    expect(doConector('📍 **Localização compartilhada**')).toBe(
      '<p>📍 <strong>Localização compartilhada</strong></p>'
    );
  });
});

describe('linhas que o próprio conector escreve, com um asterisco para negrito', () => {
  it.each([
    ['enviado pelo celular', '*📱 Enviado do WhatsApp*\n\nBom dia'],
    ['enviado pela API', '*📱 Enviado via API*\n\nBom dia'],
    ['excluída', '❌ *Esta mensagem foi excluída no WhatsApp*'],
    ['editada', 'Texto novo\n\n✏️ *Editado no WhatsApp*'],
    ['reação', '*Reagiu com* 👍'],
    ['reação removida', '*Reação removida*'],
    ['grupo', '👥 *Ana Souza (5511900000001@c.us)*\n\nOi'],
    ['grupo sem nome', '👥 *5511900000001@c.us*\n\nOi'],
    ['reação em grupo', '👥 *Ana*\n\n*Reagiu com* 👍'],
  ])('%s: igual a antes, em negrito', (_, gravado) => {
    expect(doConector(gravado)).toContain('<strong>');
    expect(doConector(gravado)).not.toContain('<em>');
    expect(doConector(gravado)).toBe(formatarWhatsapp(gravado));
  });

  it('grupo: o nome fica em negrito e o texto da pessoa, com a formatação dela', () => {
    expect(doConector('👥 *Ana*\n\n**Pedido** *urgente*')).toBe(
      '<p>👥 <strong>Ana</strong><br><br><strong>Pedido</strong> <em>urgente</em></p>'
    );
  });

  it('só a linha exata: o texto parecido do cliente é dele', () => {
    expect(doConector('*Reação removida* ontem')).toContain('<em>');
    expect(doConector('oi\n👥 *lá*')).toContain('<em>lá</em>');
    expect(doConector('👥 **Equipe**')).toContain('<strong>Equipe</strong>');
  });
});

describe('qual texto tem a leitura do conector', () => {
  it('só a caixa API ligada ao WAHA', () => {
    expect(caixaDoConector(CAIXAS[WAHA])).toBe(true);
    expect(caixaDoConector(CAIXAS[OFICIAL])).toBe(false);
    expect(caixaDoConector({ channel_type: 'Channel::Api' })).toBe(false);
    expect(caixaDoConector(undefined)).toBe(false);
  });

  it.each([
    ['recebida', { messageType: INCOMING }, FORMATOS.CONECTOR],
    [
      'eco do celular',
      { messageType: OUTGOING, contentAttributes: { externalEcho: true } },
      FORMATOS.CONECTOR,
    ],
    [
      'modelo enviado por nós',
      {
        messageType: OUTGOING,
        additionalAttributes: { templateParams: { name: 'oi' } },
      },
      FORMATOS.APP,
    ],
    [
      'robô',
      { messageType: OUTGOING, tipoDoRemetente: 'agent_bot' },
      FORMATOS.ROBO,
    ],
    [
      'pessoa no painel',
      { messageType: OUTGOING, tipoDoRemetente: 'user' },
      null,
    ],
    ['nota privada', { messageType: INCOMING, privada: true }, null],
  ])('na caixa WAHA, %s', (_, mensagem, formato) => {
    expect(formatoDoTexto({ ...mensagem, doConector: true })).toBe(formato);
  });

  it('a prévia da citada segue a mesma regra', () => {
    const citada = { content: '**a** *b*', message_type: INCOMING };
    expect(previaDaCitada(citada, { doConector: true })).toBe(
      '<p><strong>a</strong> <em>b</em></p>'
    );
    expect(previaDaCitada(citada)).toBe('<p>**a** <strong>b</strong></p>');
  });
});

describe('na conversa', () => {
  const global = () => ({
    ...montagem,
    plugins: [
      createStore({
        getters: {
          ...gettersDaMontagem,
          'inboxes/getInbox': () => id => CAIXAS[id] || {},
        },
      }),
      createI18n({
        legacy: false,
        locale: 'en',
        messages: { en },
        missingWarn: false,
        fallbackWarn: false,
      }),
    ],
    stubs: { ...montagem.stubs, NovaConversaEntrada: true },
  });

  const balao = props =>
    mount(
      defineComponent({
        setup() {
          fornecerPele(computed(() => PELES.WHATSAPP));
          fornecerFuso(computed(() => 'America/Sao_Paulo'));
          return () =>
            h(Message, {
              id: 1,
              messageType: INCOMING,
              status: MESSAGE_STATUS.SENT,
              content: '**negrito** *itálico* ~~riscado~~',
              conversationId: 7,
              inboxId: WAHA,
              createdAt: AGORA,
              currentUserId: 1,
              sender: { id: 2, name: 'Maria', type: 'contact' },
              ...props,
            });
        },
      }),
      { global: global() }
    );

  const marcas = wrapper =>
    ['strong', 'em', 's'].map(tag => wrapper.find(tag).text());

  it('balão recebido e enviado pelo celular numa caixa WAHA', () => {
    const esperado = ['negrito', 'itálico', 'riscado'];
    expect(marcas(balao())).toEqual(esperado);
    expect(
      marcas(
        balao({
          messageType: OUTGOING,
          contentAttributes: { externalEcho: true },
          sender: { id: 9, name: 'Dono', type: 'user' },
        })
      )
    ).toEqual(esperado);
  });

  it('a mesma mensagem numa caixa oficial não muda: asteriscos dobrados são texto', () => {
    const texto = balao({ inboxId: OFICIAL }).text();
    expect(texto).toContain('**negrito**');
    expect(texto).toContain('~~riscado~~');
  });

  it('a citada dentro do balão', () => {
    const citacao = balao({
      content: 'ok',
      messageType: OUTGOING,
      inReplyTo: {
        id: 5,
        content: '**Pedido** *de hoje* ~~antigo~~',
        messageType: INCOMING,
        inboxId: WAHA,
        sender: { name: 'Maria', type: 'contact' },
      },
    }).findComponent({ name: 'CitacaoDoWhatsapp' });
    expect(marcas(citacao)).toEqual(['Pedido', 'de hoje', 'antigo']);
  });

  it('a citada em cima da caixa de resposta', () => {
    const citacao = mount(CitacaoNaResposta, {
      props: {
        message: {
          id: 5,
          content: '**Pedido** *de hoje* ~~antigo~~',
          message_type: INCOMING,
          inbox_id: WAHA,
          sender: { name: 'Maria' },
        },
      },
      global: global(),
    });
    expect(marcas(citacao)).toEqual(['Pedido', 'de hoje', 'antigo']);
  });

  describe('a citada que está noutra conversa', () => {
    const solta = (quotedMessage, inboxId = WAHA) =>
      balao({ content: 'ok', inboxId, contentAttributes: { quotedMessage } })
        .findComponent({ name: 'CitacaoDoWhatsapp' })
        .find('.line-clamp-3')
        .element.innerHTML.trim();
    const achada = { messageId: 3, conversationId: 4, content: '**a** *b*' };

    it('do cliente e do celular da empresa: o texto do conector', () => {
      const esperado = '<p><strong>a</strong> <em>b</em></p>';
      expect(solta({ ...achada, senderType: 'Contact' })).toBe(esperado);
      expect(solta({ ...achada, senderType: 'User', fromPhone: true })).toBe(
        esperado
      );
    });

    it('do painel ou do robô: * continua em negrito e ** deixa de aparecer', () => {
      expect(solta({ ...achada, senderType: 'User' })).toBe(
        '<p><strong>a</strong> <strong>b</strong></p>'
      );
    });

    it('trecho cru do aparelho e caixa oficial: como antes', () => {
      const cru = { messageId: null, content: '*a* _b_', unverified: true };
      expect(solta(cru)).toBe('<p><strong>a</strong> <em>b</em></p>');
      expect(solta({ ...achada, senderType: 'Contact' }, OFICIAL)).toBe(
        '<p>**a** <strong>b</strong></p>'
      );
    });
  });
});
