import {
  ACEITA_MATERIAL,
  TIPOS_DE_MATERIAL,
  ehMaterial,
  extensaoDe,
} from '../tiposDeMaterial';

describe('tiposDeMaterial', () => {
  it('accepts the spreadsheet in csv and the presentation in pptx', () => {
    expect(TIPOS_DE_MATERIAL).toEqual(
      expect.arrayContaining(['csv', 'pptx', 'xlsx'])
    );
    expect(ACEITA_MATERIAL.split(',')).toContain('.csv');
    expect(ACEITA_MATERIAL.split(',')).toContain('.pptx');
  });

  it('reads the extension after the last dot, in any case', () => {
    expect(extensaoDe('Tabela.Preços.CSV')).toBe('csv');
    expect(extensaoDe('apresentacao.pptx')).toBe('pptx');
  });

  it('gives no extension to a name without a dot', () => {
    expect(extensaoDe('pdf')).toBe('');
    expect(extensaoDe('')).toBe('');
    expect(extensaoDe(undefined)).toBe('');
    expect(ehMaterial('pdf')).toBe(false);
  });

  it('tells a material from a file the base does not read', () => {
    expect(ehMaterial('precos.csv')).toBe(true);
    expect(ehMaterial('foto.png')).toBe(false);
    expect(ehMaterial('planilha.xls')).toBe(false);
  });
});
