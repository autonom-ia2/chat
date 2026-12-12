import { passaDoTeto, tetoEmMb } from '../../utils/pagina';

// #3540 — o teto do arquivo por formato, o mesmo do servidor (Source::Formatos.teto_do_arquivo).
describe('teto do arquivo', () => {
  const MB = 1024 * 1024;

  it('dá 50 MB a Word, PowerPoint, planilha e PDF, e 25 MB ao resto', () => {
    expect(['a.docx', 'b.PPTX', 'c.xlsx', 'd.Pdf'].map(tetoEmMb)).toEqual([
      50, 50, 50, 50,
    ]);
    expect(
      ['b.txt', 'c.md', 'd.json', 'e.csv', 'sem-extensao'].map(tetoEmMb)
    ).toEqual([25, 25, 25, 25, 25]);
  });

  it('recusa só o que passa do teto do formato', () => {
    expect(passaDoTeto({ name: 'a.docx', size: 40 * MB })).toBe(false);
    expect(passaDoTeto({ name: 'a.docx', size: 51 * MB })).toBe(true);
    expect(passaDoTeto({ name: 'a.pdf', size: 50 * MB })).toBe(false);
    expect(passaDoTeto({ name: 'a.pdf', size: 51 * MB })).toBe(true);
    expect(passaDoTeto({ name: 'a.txt', size: 26 * MB })).toBe(true);
    expect(passaDoTeto({ name: 'a.txt', size: 25 * MB })).toBe(false);
  });
});
