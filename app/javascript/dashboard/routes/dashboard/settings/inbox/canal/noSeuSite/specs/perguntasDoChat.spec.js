// #3669 — as perguntas de antes de conversar: o texto padrão em inglês do servidor vira proposta em português, só para
// quem pode mudar e com o painel em português; o resto aparece como está salvo.
import {
  MENSAGEM_EM_INGLES,
  moverPergunta,
  perguntasDoCanal,
} from '../perguntasDoChat';

const traduzir = ({ nome, campo }) => `pt:${nome}:${campo}`;

const canal = campos => ({
  pre_chat_form_options: {
    pre_chat_message: MENSAGEM_EM_INGLES,
    pre_chat_fields: campos,
  },
});

const PADRAO = [
  {
    name: 'emailAddress',
    label: 'Email Id',
    placeholder: 'Please enter your email address',
    type: 'email',
    field_type: 'standard',
    required: false,
    enabled: false,
  },
  {
    name: 'fullName',
    label: 'Seu nome',
    placeholder: 'fullName',
    type: 'text',
    field_type: 'standard',
    required: false,
    enabled: true,
  },
];

describe('perguntasDoCanal', () => {
  it('proposes Portuguese texts for the English defaults and says so', () => {
    const { mensagem, perguntas, traduziu } = perguntasDoCanal({
      inbox: canal(PADRAO),
      atributos: [],
      traduzir,
    });
    expect(traduziu).toBe(true);
    expect(mensagem).toBeNull();
    expect(perguntas[0]).toMatchObject({
      name: 'emailAddress',
      label: 'pt:emailAddress:ROTULO',
      placeholder: 'pt:emailAddress:EXEMPLO',
    });
    // O rótulo que a pessoa escreveu fica; só o exemplo padrão é trocado.
    expect(perguntas[1]).toMatchObject({
      label: 'Seu nome',
      placeholder: 'pt:fullName:EXEMPLO',
      enabled: true,
    });
  });

  it('keeps what is saved when there is no translation (read-only or another language)', () => {
    const { mensagem, perguntas, traduziu } = perguntasDoCanal({
      inbox: canal(PADRAO),
      atributos: [],
      traduzir: null,
    });
    expect(traduziu).toBe(false);
    expect(mensagem).toBe(MENSAGEM_EM_INGLES);
    expect(perguntas[0].label).toBe('Email Id');
  });

  it('keeps an empty example empty, as the site chat shows it', () => {
    const { traduziu, perguntas } = perguntasDoCanal({
      inbox: {
        pre_chat_form_options: {
          pre_chat_message: 'Fale com a gente',
          pre_chat_fields: [{ ...PADRAO[1], placeholder: '' }],
        },
      },
      atributos: [],
      traduzir,
    });
    expect(traduziu).toBe(false);
    expect(perguntas[0].placeholder).toBe('');
  });

  it('counts only what the site shows: a question turned off in English does not', () => {
    const lido = perguntasDoCanal({
      inbox: {
        pre_chat_form_options: {
          pre_chat_message: 'Fale com a gente',
          pre_chat_fields: [PADRAO[0]],
        },
      },
      atributos: [],
      traduzir,
    });
    expect(lido).toMatchObject({
      perguntasEmIngles: false,
      mensagemEmIngles: false,
      traduziu: false,
    });
    // A tela continua mostrando o texto em português, para quando a pessoa ligar a pergunta.
    expect(lido.perguntas[0].label).toBe('pt:emailAddress:ROTULO');
  });
});

describe('moverPergunta', () => {
  it('moves a question up or down and stops at the ends', () => {
    expect(moverPergunta(['a', 'b', 'c'], 1, -1)).toEqual(['b', 'a', 'c']);
    expect(moverPergunta(['a', 'b', 'c'], 1, 1)).toEqual(['a', 'c', 'b']);
    expect(moverPergunta(['a', 'b'], 0, -1)).toEqual(['a', 'b']);
    expect(moverPergunta(['a', 'b'], 1, 1)).toEqual(['a', 'b']);
  });
});
