export const linkDoWhatsapp = (numero, texto) =>
  numero ? `https://wa.me/${numero}?text=${encodeURIComponent(texto)}` : '';
