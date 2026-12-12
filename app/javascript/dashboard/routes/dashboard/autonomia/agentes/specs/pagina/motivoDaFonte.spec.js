import {
  ACAO,
  avisoDaFonte,
  esperaAteANovaLeitura,
  horaDaNovaLeitura,
  problemaDaFonte,
  rotuloDoJaContei,
  tentandoDeNovo,
} from '../../utils/motivoDaFonte';

// #3532 — o motivo do servidor vira título, texto e no máximo duas ações, e nenhuma ação leva a um lugar que não existe.
const M = 'AGENTS.JORNADA.PAGINA.SABE.MOTIVO';
const TUDO = {
  podeContar: true,
  podeCorrigirEndereco: true,
  podeReler: true,
  podeColocarCredito: true,
};
const AGORA = new Date('2026-12-09T17:40:00Z');
const site = (motivo, extra = {}) => ({
  source_type: 'link',
  reference: 'https://loja.com.br',
  status: 'failed',
  motivo,
  ...extra,
});

describe('problemaDaFonte', () => {
  // #3675 — `jaContei`: o site que oferece contar na conversa também oferece tirá-lo depois de contar.
  it.each([
    ['site_fechado', 'SITE_FECHADO', [ACAO.CONTAR, ACAO.ARQUIVO], true],
    ['site_sem_texto', 'SITE_SEM_TEXTO', [ACAO.CONTAR, ACAO.ARQUIVO], true],
    [
      'site_nao_existe',
      'SITE_NAO_EXISTE',
      [ACAO.ENDERECO, ACAO.ARQUIVO],
      false,
    ],
    ['site_fora_do_ar', 'SITE_FORA_DO_AR', [ACAO.CONTAR, ACAO.ARQUIVO], true],
    [
      'site_nao_e_pagina',
      'SITE_NAO_E_PAGINA',
      [ACAO.CONTAR, ACAO.ARQUIVO],
      true,
    ],
    [
      'arquivo_sem_texto',
      'ARQUIVO_SEM_TEXTO',
      [ACAO.ARQUIVO, ACAO.CONTAR],
      true,
    ],
    ['arquivo_estragado', 'ARQUIVO_ESTRAGADO', [ACAO.ARQUIVO], false],
    ['pdf_protegido', 'PDF_PROTEGIDO', [ACAO.ARQUIVO, ACAO.CONTAR], true],
    ['erro_nosso', 'ERRO_NOSSO', [ACAO.CONTAR, ACAO.LER], true],
    // A versão anterior continua em uso: tirar o site tiraria o que funciona.
    ['ficou_a_anterior', 'FICOU_A_ANTERIOR', [ACAO.LER, ACAO.CONTAR], false],
    ['cobre_pouco', 'COBRE_POUCO', [ACAO.ARQUIVO, ACAO.CONTAR], true],
    ['ocr', 'OCR', [ACAO.ARQUIVO, ACAO.CONTAR], true],
    ['arquivo_vazio', 'ARQUIVO_VAZIO', [ACAO.ARQUIVO, ACAO.CONTAR], true],
    ['ia_sem_credito', 'IA_SEM_CREDITO', [ACAO.CREDITO, ACAO.LER], false],
  ])(
    'says what happened with %s and gives the step',
    (motivo, chave, acoes, jaContei) => {
      expect(problemaDaFonte(site(motivo), { ...TUDO, agora: AGORA })).toEqual({
        titulo: `${M}.${chave}.TITULO`,
        texto: `${M}.${chave}.TEXTO`,
        acoes,
        agendado: false,
        jaContei,
      });
    }
  );

  // #3542 — sem a conversa, quem não tem a senha pede uma cópia sem senha a quem mandou.
  it('without the conversation, the PDF with a password only asks for a copy without it', () => {
    expect(
      problemaDaFonte(site('pdf_protegido', { source_type: 'pdf' }), {
        ...TUDO,
        podeContar: false,
      })
    ).toMatchObject({
      texto: `${M}.PDF_PROTEGIDO.TEXTO_SEM_CONVERSA`,
      acoes: [ACAO.ARQUIVO],
    });
  });

  // #3540 — e no arquivo grande demais, que nunca foi lido: tirá-lo não muda o atendimento.
  it('offers "Já contei" on a site and on a file too big to read, never on another file or without a conversation', () => {
    const arquivo = { ...site('arquivo_sem_texto'), source_type: 'file' };
    expect(problemaDaFonte(arquivo, { ...TUDO, agora: AGORA }).jaContei).toBe(
      false
    );
    const grande = { ...site('grande_demais'), source_type: 'pdf' };
    expect(problemaDaFonte(grande, { ...TUDO, agora: AGORA }).jaContei).toBe(
      true
    );
    expect(rotuloDoJaContei(grande)).toBe(`${M}.ACAO.JA_CONTEI_ARQUIVO`);
    expect(rotuloDoJaContei(site('site_fechado'))).toBe(`${M}.ACAO.JA_CONTEI`);
    expect(
      problemaDaFonte(site('site_fechado'), {
        ...TUDO,
        podeContar: false,
        agora: AGORA,
      }).jaContei
    ).toBe(false);
  });

  it('keeps the old text when the server sent no known reason', () => {
    expect(problemaDaFonte(site(null), TUDO)).toBeNull();
    expect(problemaDaFonte(site('sem_cabecalho'), TUDO)).toBeNull();
    expect(problemaDaFonte(site('aceito_com_aviso'), TUDO)).toBeNull();
  });

  it('while the reading by itself is still ahead, asks nothing and only offers the conversation', () => {
    const fonte = site('site_fora_do_ar', {
      nova_leitura_em: '2026-12-09T18:40:00Z',
    });
    expect(problemaDaFonte(fonte, { ...TUDO, agora: AGORA })).toEqual({
      titulo: `${M}.SITE_FORA_DO_AR.TITULO`,
      texto: `${M}.SITE_FORA_DO_AR.AGENDADO`,
      acoes: [ACAO.CONTAR],
      agendado: true,
      jaContei: false,
    });
  });

  it('once the time passed without the reading starting, shows the final text with its actions', () => {
    const fonte = site('erro_nosso', {
      nova_leitura_em: '2026-12-09T17:00:00Z',
    });
    const problema = problemaDaFonte(fonte, { ...TUDO, agora: AGORA });
    expect(problema.agendado).toBe(false);
    expect(problema.texto).toBe(`${M}.ERRO_NOSSO.TEXTO`);
    expect(problema.acoes).toEqual([ACAO.CONTAR, ACAO.LER]);
  });

  it('without the conversation, leads to a file and the text says so', () => {
    const problema = problemaDaFonte(site('site_fechado'), {
      podeCorrigirEndereco: true,
      podeReler: true,
    });
    expect(problema.texto).toBe(`${M}.SITE_FECHADO.TEXTO_SEM_CONVERSA`);
    expect(problema.acoes).toEqual([ACAO.ARQUIVO]);

    const agendado = problemaDaFonte(
      site('erro_nosso', { nova_leitura_em: '2026-12-09T18:40:00Z' }),
      { agora: AGORA }
    );
    expect(agendado.texto).toBe(`${M}.ERRO_NOSSO.AGENDADO_SEM_CONVERSA`);
    expect(agendado.acoes).toEqual([ACAO.ARQUIVO]);
  });

  it('where the address cannot be fixed or the material read again, those buttons do not show', () => {
    expect(problemaDaFonte(site('site_nao_existe'), {}).acoes).toEqual([
      ACAO.ARQUIVO,
    ]);
    expect(
      problemaDaFonte(site('erro_nosso'), { podeContar: true }).acoes
    ).toEqual([ACAO.CONTAR]);
  });

  it('a site never talks about an "original file"', () => {
    expect(problemaDaFonte(site('pouco_para_usar'), TUDO).texto).toBe(
      `${M}.POUCO_PARA_USAR.TEXTO_SITE`
    );
    // Sem a conversa, o texto não manda colar o site nela.
    expect(problemaDaFonte(site('pouco_para_usar'), {}).texto).toBe(
      `${M}.POUCO_PARA_USAR.TEXTO_SITE_SEM_CONVERSA`
    );
    const pdf = { ...site('pouco_para_usar'), source_type: 'pdf' };
    expect(problemaDaFonte(pdf, TUDO)).toMatchObject({
      texto: `${M}.POUCO_PARA_USAR.TEXTO`,
      acoes: [ACAO.ARQUIVO, ACAO.CONTAR],
    });
  });

  // #3541 — o PDF de um link (ou a página enorme): a pessoa não tem o arquivo à mão; contar o que importa vem primeiro.
  it('too big at an address: tells what matters first, or saves only the pages that matter', () => {
    expect(problemaDaFonte(site('grande_demais'), TUDO)).toMatchObject({
      texto: `${M}.GRANDE_DEMAIS.TEXTO_SITE`,
      acoes: [ACAO.CONTAR, ACAO.ARQUIVO],
    });
    expect(problemaDaFonte(site('grande_demais'), {})).toMatchObject({
      texto: `${M}.GRANDE_DEMAIS.TEXTO_SITE_SEM_CONVERSA`,
      acoes: [ACAO.ARQUIVO],
    });
  });

  // #3540 — o arquivo que nem em parte deu para ler: contar o que importa, nunca "mande um menor" a quem não sabe cortar.
  it('too big a file: tells what matters first, or sends another file where there is no chat', () => {
    const pdf = { ...site('grande_demais'), source_type: 'pdf' };
    expect(problemaDaFonte(pdf, TUDO)).toMatchObject({
      texto: `${M}.GRANDE_DEMAIS.TEXTO`,
      acoes: [ACAO.CONTAR, ACAO.ARQUIVO],
    });
    expect(problemaDaFonte(pdf, {})).toMatchObject({
      texto: `${M}.GRANDE_DEMAIS.TEXTO_SEM_CONVERSA`,
      acoes: [ACAO.ARQUIVO],
    });
  });

  it('where the address cannot be fixed, the text leads to the Base, which fixes it', () => {
    expect(
      problemaDaFonte(site('site_nao_existe'), { podeContar: true }).texto
    ).toBe(`${M}.SITE_NAO_EXISTE.TEXTO_SEM_ENDERECO`);
  });

  it('out of credit: the step is putting credit; where it cannot read again, sending again', () => {
    const pdf = { ...site('ia_sem_credito'), source_type: 'pdf' };
    expect(
      problemaDaFonte(pdf, { podeContar: true, podeColocarCredito: true })
    ).toMatchObject({
      texto: `${M}.IA_SEM_CREDITO.TEXTO_SEM_RELER`,
      acoes: [ACAO.CREDITO, ACAO.ARQUIVO],
    });
  });

  it('out of credit, for whoever does not look after the key: tell the administrator, no button to a page that refuses', () => {
    const pdf = { ...site('ia_sem_credito'), source_type: 'pdf' };
    expect(problemaDaFonte(pdf, { podeReler: true })).toMatchObject({
      texto: `${M}.IA_SEM_CREDITO.TEXTO_AVISAR`,
      acoes: [ACAO.LER],
    });
    expect(problemaDaFonte(pdf, { podeContar: true })).toMatchObject({
      texto: `${M}.IA_SEM_CREDITO.TEXTO_AVISAR_SEM_RELER`,
      acoes: [ACAO.ARQUIVO],
    });
  });

  it('a photo that did not open asks for another photo, not a PDF', () => {
    const foto = { source_type: 'foto', status: 'failed', reference: 'a.jpg' };
    expect(
      problemaDaFonte({ ...foto, motivo: 'arquivo_estragado' }, TUDO)
    ).toMatchObject({
      titulo: `${M}.FOTO_ESTRAGADA.TITULO`,
      acoes: [ACAO.FOTO, ACAO.CONTAR],
    });
  });

  it('asks for another photo when the letters of a photo could not be read', () => {
    const foto = {
      source_type: 'foto',
      status: 'ready',
      motivo: 'ocr',
      reference: 'cardapio.jpg',
    };
    expect(problemaDaFonte(foto, TUDO)).toMatchObject({
      titulo: `${M}.FOTO_ILEGIVEL.TITULO`,
      acoes: [ACAO.FOTO, ACAO.CONTAR],
    });
  });
});

describe('avisoDaFonte', () => {
  const fraca = faltou => ({
    status: 'ready',
    motivo: 'aceito_com_aviso',
    review: { status: 'accepted', label: 'fraca', faltou },
  });

  it('says what is missing in a weak material that went in', () => {
    expect(
      avisoDaFonte(fraca(['precos', 'prazos']), { podeContar: true })
    ).toEqual({
      texto: `${M}.AVISO`,
      itens: [`${M}.FALTOU.PRECOS`, `${M}.FALTOU.PRAZOS`],
      acao: ACAO.CONTAR,
    });
    expect(avisoDaFonte(fraca(['precos']))).toMatchObject({
      texto: `${M}.AVISO_SEM_CONVERSA`,
      acao: ACAO.ARQUIVO,
    });
  });

  // #3579 — o oficial do contratado: diz quem cuida, sem pedir um arquivo que a pessoa não tem como mandar.
  it('on a material we take care of, says so and asks for nothing', () => {
    expect(
      avisoDaFonte(fraca(['precos']), { podeContar: true, mantido: true })
    ).toEqual({
      texto: `${M}.AVISO_MANTIDO`,
      itens: [`${M}.FALTOU.PRECOS`],
      acao: null,
    });
  });

  it('without the list, shows only Ready', () => {
    expect(avisoDaFonte(fraca([]), { podeContar: true })).toBeNull();
    expect(
      avisoDaFonte(fraca(['desconhecido']), { podeContar: true })
    ).toBeNull();
  });
});

describe('horaDaNovaLeitura', () => {
  it('shows the time in the account time zone, not the device one', () => {
    const fonte = { nova_leitura_em: '2026-12-09T18:40:00Z' };
    expect(
      horaDaNovaLeitura(fonte, { fuso: 'America/Sao_Paulo', idioma: 'pt-BR' })
    ).toBe('15:40');
    expect(
      horaDaNovaLeitura(fonte, { fuso: 'Europe/Lisbon', idioma: 'pt-BR' })
    ).toBe('18:40');
    expect(horaDaNovaLeitura({}, { fuso: 'UTC', idioma: 'pt-BR' })).toBe('');
  });
});

describe('tentandoDeNovo', () => {
  it('knows when the server is reading again by itself', () => {
    expect(tentandoDeNovo({ metadata: { progresso: { tentativa: 2 } } })).toBe(
      true
    );
    expect(tentandoDeNovo({ metadata: { progresso: { pagina: 1 } } })).toBe(
      false
    );
  });

  describe('revisão que não terminou', () => {
    it('offers reading again, never says it already tried', () => {
      const fonte = {
        source_type: 'pdf',
        status: 'ready',
        motivo: 'revisao_incompleta',
      };
      expect(problemaDaFonte(fonte, TUDO)).toMatchObject({
        titulo: `${M}.REVISAO_INCOMPLETA.TITULO`,
        texto: `${M}.REVISAO_INCOMPLETA.TEXTO`,
        acoes: [ACAO.LER, ACAO.CONTAR],
      });
    });

    it('with the new check scheduled, says the time and asks nothing', () => {
      const fonte = {
        source_type: 'pdf',
        status: 'ready',
        motivo: 'revisao_incompleta',
        nova_leitura_em: '2026-12-09T18:40:00Z',
      };
      expect(problemaDaFonte(fonte, { ...TUDO, agora: AGORA })).toMatchObject({
        texto: `${M}.REVISAO_INCOMPLETA.AGENDADO`,
        acoes: [ACAO.CONTAR],
        agendado: true,
      });
      expect(problemaDaFonte(fonte, { agora: AGORA }).texto).toBe(
        `${M}.REVISAO_INCOMPLETA.AGENDADO_SEM_CONVERSA`
      );
    });

    it('without the conversation, points to Read again only where that button exists', () => {
      const fonte = {
        source_type: 'pdf',
        status: 'ready',
        motivo: 'revisao_incompleta',
      };
      expect(problemaDaFonte(fonte, { podeReler: true })).toMatchObject({
        texto: `${M}.REVISAO_INCOMPLETA.TEXTO_SEM_CONVERSA`,
        acoes: [ACAO.LER, ACAO.ARQUIVO],
      });
      expect(problemaDaFonte(fonte, {})).toMatchObject({
        texto: `${M}.REVISAO_INCOMPLETA.TEXTO_SEM_CONVERSA_SEM_RELER`,
        acoes: [ACAO.ARQUIVO],
      });
    });
  });

  describe('foto sem a conversa', () => {
    it('shows only "send another photo", not two buttons that do the same', () => {
      const foto = { source_type: 'foto', status: 'ready', motivo: 'ocr' };
      expect(problemaDaFonte(foto, {}).acoes).toEqual([ACAO.FOTO]);
    });
  });

  describe('esperaAteANovaLeitura', () => {
    it('waits until the earliest reading by itself, with a margin', () => {
      const agora = Date.parse('2026-12-09T17:40:00Z');
      expect(
        esperaAteANovaLeitura(
          [
            { nova_leitura_em: '2026-12-09T18:40:00Z' },
            { nova_leitura_em: '2026-12-09T18:00:00Z' },
            { nova_leitura_em: '2026-12-09T17:00:00Z' },
            {},
          ],
          agora
        )
      ).toBe(20 * 60 * 1000 + 60 * 1000);
      expect(esperaAteANovaLeitura([{}], agora)).toBeNull();
    });

    // #3543 — o site pronto com uma página que não abriu também é relido na hora da nova tentativa.
    it('also waits for the new try of the site pages that did not open', () => {
      const agora = Date.parse('2026-12-09T17:40:00Z');
      expect(
        esperaAteANovaLeitura(
          [
            { nova_leitura_em: '2026-12-09T18:40:00Z' },
            {
              metadata: { site: { nova_tentativa_em: '2026-12-09T17:50:00Z' } },
            },
          ],
          agora
        )
      ).toBe(10 * 60 * 1000 + 60 * 1000);
    });
  });
});
