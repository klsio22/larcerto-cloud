-- Uma tabela so, com no maximo 10 colunas (REQ05). Fotos sao arquivos em storage/uploads/<id>/; capa guarda o nome da principal.
-- Roda no primeiro start do Compose e a cada apply do Ansible, entao tem de continuar idempotente.
CREATE TABLE IF NOT EXISTS imoveis (
  id              INT AUTO_INCREMENT PRIMARY KEY,
  titulo          VARCHAR(120) NOT NULL,
  tipo            ENUM('kitnet','apartamento','casa','quarto','republica') NOT NULL,
  preco           DECIMAL(8,2) NOT NULL,
  bairro          VARCHAR(60)  NOT NULL,
  campus          ENUM('UTFPR','Unicentro','Qualquer campus') NOT NULL,
  verificado      BOOLEAN NOT NULL DEFAULT 0,
  anunciante_nome VARCHAR(80)  NOT NULL,
  anunciante_tipo ENUM('locador','imobiliaria') NOT NULL,
  capa            CHAR(32) NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Bancos criados antes das fotos ganham a coluna; nos demais nao faz nada.
ALTER TABLE imoveis ADD COLUMN IF NOT EXISTS capa CHAR(32) NULL;
