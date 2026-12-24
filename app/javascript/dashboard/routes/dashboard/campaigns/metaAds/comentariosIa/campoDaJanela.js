// O campo de texto das janelas de Cuidar dos comentários (ResponderComentario, MandarNoPrivado). No escuro, o contorno do campo padrão do
// painel venceria o daqui; no claro, sobraria um segundo por fora. O contorno é borda, não `ring`: o texto que rola é cortado antes dela, e no foco o respiro cede 1 px para nada andar.
export const CAMPO_DA_JANELA =
  'm-0 h-auto w-full resize-none rounded-2xl border border-solid border-n-strong bg-n-alpha-1 p-[15px] text-lg leading-7 text-n-slate-12 [field-sizing:content] placeholder:text-n-slate-11 focus:border-2 focus:border-n-brand focus:p-[14px] focus:outline-none focus:ring-0 outline-transparent hover:outline-transparent dark:outline-transparent dark:placeholder:text-n-slate-11 dark:hover:outline-transparent dark:focus:outline-transparent';
